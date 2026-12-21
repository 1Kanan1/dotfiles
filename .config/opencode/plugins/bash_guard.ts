#!/usr/bin/env bun
/**
 * Shell-use guard ported from ~/.gemini/config/hooks/bash_guard.py.
 *
 * Strips a redundant leading `cd <cwd>`, blocks shell file readers and loops,
 * and rewrites plain find / recursive grep to fd / rg.
 */

import { basename } from "node:path"
import { realpathSync } from "node:fs"
import { Denied, expandHome, resolveFrom, shlexJoin, shlexSplit, stripQuoted } from "./lib/shell.ts"

const CTRL_OPS = new Set(["&&", "||", ";"])
const REDIR_TOKENS = new Set([">", ">>", "<", "<<", "<&", ">&", "&>", "&>>", "1>", "1>>"])
const SUBSHELL_TOKENS = ["$(", "`", "<<", "<(", ">("]
const LOOP_RE = /(?:^|[;|&({\n])\s*(?:for|while|until)\b.*?\bdo\b([\s\S]*?)\bdone\b/g
const LOOP_CMD_PREFIX =
  "(?:^|[;&({\\n]|\\|\\||\\b(?:then|else|do|if|elif)\\b)\\s*" +
  "(?:[A-Za-z_][A-Za-z0-9_]*=\\S*\\s+)*" +
  "(?:(?:command|time|nohup|env)\\s+)*" +
  "(?:/[\\w./-]*/)?"
const LOOP_INSPECT_CMD_RE = new RegExp(LOOP_CMD_PREFIX + "(cat|head|tail|sed|awk|nl|bat)\\b")
const LOOP_GREP_CMD_RE = new RegExp(LOOP_CMD_PREFIX + "(grep|egrep|fgrep)\\b")
const AFTER_DONE_REDIR_RE = /^\s*(?:2>\s*(?:\/dev\/null|&1)\s*)*(?:[01]?>>?|&>>?)/
const SED_STMT_RE = /^(?:\d+(?:,(?:\d+|\$))?|\/[^/\n]+\/)(?:p|q)$/
const ENV_ASSIGN_RE = /^[A-Za-z_][A-Za-z0-9_]*=.*$/
const BRE_UNSAFE_RE = /[()+?{}|]|\\[<>\d]/
const ERE_UNSAFE_RE = /\\[<>\d]/

const INSPECT_XARGS = new Set(["cat", "head", "tail", "sed", "nl", "bat"])
const GREP_CMDS = new Set(["grep", "egrep", "fgrep"])
const READ_LIMITERS = new Set(["head", "tail", "grep", "rg", "wc", "sort"])
const READ_TOOL_ERROR =
  "Blocked. Use read with path and offset/limit. Do not retry with another shell reader."
const FOLLOW_FLAGS = new Set(["-f", "-F", "--follow", "--retry"])
const FIND_TYPES = new Set(["f", "d", "l", "s", "p", "b", "c"])
const IGNORED_PATH_SEGMENTS = new Set(["node_modules", "vendor"])
const FIND_ONLY_FLAGS = new Set([
  "-delete", "-exec", "-execdir", "-ok", "-okdir", "-perm", "-newer", "-anewer",
  "-cnewer", "-o", "-or", "-not", "!", "(", ")", "-printf", "-fprintf", "-fls",
  "-fprint", "-fprint0", "-inum", "-links", "-atime", "-amin", "-ctime", "-cmin", "-prune",
])
const GREP_BOOL_FLAGS: Record<string, string> = {
  i: "-i", v: "-v", w: "-w", x: "-x", c: "-c", l: "-l", n: "-n",
  o: "-o", q: "-q", H: "-H", h: "--no-filename", s: "--no-messages",
  "--ignore-case": "-i", "--invert-match": "-v", "--word-regexp": "-w",
  "--line-regexp": "-x", "--count": "-c", "--files-with-matches": "-l",
  "--line-number": "-n", "--only-matching": "-o", "--quiet": "-q", "--silent": "-q",
  "--with-filename": "-H", "--no-filename": "--no-filename", "--no-messages": "--no-messages",
}
const GREP_NUM_FLAGS: Record<string, string> = {
  m: "-m", A: "-A", B: "-B", C: "-C",
  "--max-count": "-m", "--after-context": "-A", "--before-context": "-B", "--context": "-C",
}
const GREP_MODE_FLAGS: Record<string, string> = {
  E: "ere", F: "fixed", G: "bre",
  "--extended-regexp": "ere", "--fixed-strings": "fixed", "--basic-regexp": "bre",
}

function tokenize(command: string): string[] | null {
  if (SUBSHELL_TOKENS.some((s) => command.includes(s))) return null
  return shlexSplit(command, ";&|><")
}

function unwrapStage(stage: string[]): [string, string[]] {
  let i = 0
  while (i < stage.length) {
    const tok = stage[i]
    if (ENV_ASSIGN_RE.test(tok)) {
      i++
      continue
    }
    const base = basename(tok)
    if (["command", "time", "nohup", "env", "nice"].includes(base)) {
      i++
      while (i < stage.length) {
        const arg = stage[i]
        if (arg === "--") {
          i++
          break
        }
        if ((base === "env" && ["-u", "-C", "-S"].includes(arg)) || (base === "nice" && arg === "-n")) {
          i += 2
        } else if (arg.startsWith("-") || (base === "env" && ENV_ASSIGN_RE.test(arg))) {
          i++
        } else {
          break
        }
      }
      continue
    }
    return [base, stage.slice(i + 1)]
  }
  return ["", []]
}

function inOpenFindExec(stage: string[]): boolean {
  const [exe, args] = stage.length ? unwrapStage(stage) : ["", []]
  if (exe !== "find") return false
  let inExec = false
  for (const a of args) {
    if (a === "-exec" || a === "-execdir") inExec = true
    else if (inExec && (a === ";" || a === "+")) inExec = false
  }
  return inExec
}

type Clause = { pipeline: string[][]; hasRedir: boolean }

function splitClauses(tokens: string[]): Clause[] | null {
  const clauses: Clause[] = []
  let pipeline: string[][] = []
  let stage: string[] = []
  let hasRedir = false
  let i = 0
  while (i < tokens.length) {
    const tok = tokens[i]
    if (tok === ";" && inOpenFindExec(stage)) {
      stage.push(tok)
    } else if (CTRL_OPS.has(tok) || tok === "|") {
      if (!stage.length) return null
      pipeline.push(stage)
      stage = []
      if (tok !== "|") {
        clauses.push({ pipeline, hasRedir })
        pipeline = []
        hasRedir = false
      }
    } else if (REDIR_TOKENS.has(tok) || (tok.length >= 2 && /\d/.test(tok[0]) && "><".includes(tok[1]))) {
      if (tok === "2>" && i + 1 < tokens.length && tokens[i + 1] === "/dev/null") {
        i += 2
        continue
      }
      if (tok === "2>&" && i + 1 < tokens.length && tokens[i + 1] === "1") {
        i += 2
        continue
      }
      if (tok !== "2>&1" && tok !== "2>/dev/null") hasRedir = true
    } else {
      stage.push(tok)
    }
    i++
  }
  if (stage.length) {
    pipeline.push(stage)
    clauses.push({ pipeline, hasRedir })
  } else if (pipeline.length) {
    return null
  }
  return clauses
}

function stripRedundantCd(command: string, cwd: string): [string, boolean] {
  if (!cwd) return [command, false]
  const m = /^\s*cd\s+(.+?)\s*(&&|;)\s*([\s\S]+)$/.exec(command)
  if (!m) return [command, false]
  const parts = shlexSplit(m[1])
  if (!parts || parts.length !== 1) return [command, false]
  const raw = expandHome(parts[0])
  const resolved = resolveFrom(raw, cwd)
  let realCwd: string
  let realTarget: string
  try {
    realCwd = realpathSync(cwd)
    realTarget = realpathSync(resolved)
  } catch {
    return [command, false]
  }
  return realTarget === realCwd ? [m[3], true] : [command, false]
}

function hasOperands(args: string[], valueFlags: Set<string>): boolean {
  let i = 0
  while (i < args.length) {
    const a = args[i]
    if (a === "--") return i + 1 < args.length
    if (a.startsWith("-") && a !== "-") {
      i += [...valueFlags].some((vf) => a.startsWith(`${vf}=`)) ? 1 : valueFlags.has(a) ? 2 : 1
      continue
    }
    return true
  }
  return false
}

function isSedPrint(args: string[]): boolean {
  if (args.some((a) => a.startsWith("-i") || a.startsWith("--in-place") || a.startsWith("-f") || a.startsWith("--file"))) return false
  if (!args.some((a) => a === "-n" || (a.startsWith("-") && !a.startsWith("--") && a.includes("n")))) return false
  const scripts: string[] = []
  let i = 0
  while (i < args.length) {
    const a = args[i]
    if ((a === "-e" || a === "--expression") && i + 1 < args.length) {
      scripts.push(args[i + 1])
      i += 2
    } else if (a.startsWith("-")) {
      i++
    } else {
      const parts = a.split(";").map((p) => p.trim()).filter(Boolean)
      if (!scripts.length && parts.length && parts.every((p) => SED_STMT_RE.test(p))) scripts.push(a)
      i++
    }
  }
  return Boolean(scripts.length) &&
    scripts.every((s) => s.split(";").map((p) => p.trim()).filter(Boolean).every((p) => SED_STMT_RE.test(p)))
}

function isAwkRead(args: string[]): boolean {
  if (args.some((a) => a.startsWith("-i") || a === "-f" || a === "--file")) return false
  const programs: string[] = []
  const files: string[] = []
  let i = 0
  while (i < args.length) {
    const a = args[i]
    if ((a === "-F" || a === "-v") && i + 1 < args.length) {
      i += 2
    } else if (a.startsWith("-")) {
      i++
    } else {
      ;(programs.length ? files : programs).push(a)
      i++
    }
  }
  return Boolean(programs.length && files.length) && !/\bsystem\s*\(|>>?|\|/.test(programs[0])
}

function xargsInspectTarget(stage: string[]): string | null {
  const [exe, args] = unwrapStage(stage)
  if (exe !== "xargs") return null
  let i = 0
  while (i < args.length) {
    const a = args[i]
    if (["-I", "-n", "-P", "-L", "-s", "-d", "-E"].includes(a)) {
      i += 2
    } else if (a.startsWith("-")) {
      i++
    } else {
      const target = basename(a)
      return INSPECT_XARGS.has(target) || GREP_CMDS.has(target) ? target : null
    }
  }
  return null
}

function findExecGrep(exe: string, args: string[]): string | null {
  const flags = exe === "find" ? new Set(["-exec", "-execdir"]) : new Set(["-x", "-X", "--exec", "--exec-batch"])
  for (let i = 0; i < args.length; i++) {
    const a = args[i]
    if (flags.has(a) && i + 1 < args.length) {
      const target = basename(args[i + 1])
      if (GREP_CMDS.has(target)) return target
    }
  }
  return null
}

function isEnvTarget(raw: string): boolean {
  if (raw.startsWith("--exclude") || raw.startsWith("!")) return false
  if (raw.includes(".env*")) return true
  const name = basename(raw.trim().replace(/^['"]+|['"]+$/g, "").replace(/\/+$/, ""))
  return Boolean(name) && !name.endsWith(".example") && (name === ".env" || name.startsWith(".env."))
}

function argsTargetEnv(args: string[]): boolean {
  for (let i = 0; i < args.length; i++) {
    if (i > 0 && args[i - 1] === "--exclude") continue
    if (isEnvTarget(args[i])) return true
  }
  return false
}

function hasHiddenSegment(path: string): boolean {
  return path.split("/").some((p) => p.startsWith(".") && p !== "." && p !== "..")
}

function isRecursiveGrep(args: string[]): boolean {
  for (const a of args) {
    if (a === "--") return false
    if (["-r", "-R", "--recursive", "--dereference-recursive"].includes(a)) return true
    if (a.startsWith("-") && !a.startsWith("--")) {
      for (const ch of a.slice(1)) {
        if (ch === "r" || ch === "R") return true
        if (["e", "f", "m", "A", "B", "C", "d"].includes(ch)) break
      }
    }
  }
  return false
}

function translateFindToFd(args: string[]): string[] | null {
  let i = 0
  const paths: string[] = []
  while (i < args.length && !args[i].startsWith("-") && args[i] !== "!" && args[i] !== "(") {
    if (/[?*[]/.test(args[i])) return null
    paths.push(args[i])
    i++
  }

  const nameGlobs: { glob: string; insensitive: boolean }[] = []
  const excludes: string[] = []
  const types: string[] = []
  const extra: string[] = []
  while (i < args.length) {
    const tok = args[i]
    if (["-a", "-and", "-print"].includes(tok)) {
      i++
    } else if (tok === "-print0") {
      extra.push("-0")
      i++
    } else if ((tok === "-maxdepth" || tok === "-mindepth") && i + 1 < args.length && /^\d+$/.test(args[i + 1])) {
      extra.push(tok === "-maxdepth" ? "-d" : "--min-depth", args[i + 1])
      i += 2
    } else if (tok === "-type" && i + 1 < args.length) {
      const parts = args[i + 1].split(",")
      if (!parts.length || !parts.every((t) => FIND_TYPES.has(t))) return null
      types.push(...parts)
      i += 2
    } else if ((tok === "-name" || tok === "-iname") && i + 1 < args.length) {
      nameGlobs.push({ glob: args[i + 1], insensitive: tok === "-iname" })
      i += 2
    } else if ((tok === "-not" || tok === "!") && i + 2 < args.length && ["-name", "-path", "-wholename"].includes(args[i + 1])) {
      let ex = args[i + 2]
      if (args[i + 1] !== "-name") {
        ex = ex.startsWith("./") ? ex.slice(2) : ex
        if (paths.length === 1 && paths[0] !== ".") {
          const prefix = paths[0].replace(/\/+$/, "") + "/"
          if (ex.startsWith(prefix)) ex = ex.slice(prefix.length)
        }
        ex = ex.startsWith("*/") ? "**/" + ex.slice(2) : ex
        ex = ex.endsWith("/*") ? ex.slice(0, -2) + "/**" : ex
      }
      excludes.push(ex)
      i += 3
    } else {
      return null
    }
  }

  const caseModes = new Set(nameGlobs.map((n) => n.insensitive))
  if (caseModes.size > 1 || [...paths, ...nameGlobs.map((n) => n.glob)].some((x) => isEnvTarget(x))) return null

  const hidden = paths.some(hasHiddenSegment) || nameGlobs.some((n) => n.glob.startsWith(".") || n.glob.includes("/."))
  const noIgnore = paths.some((p) => p.split("/").some((seg) => IGNORED_PATH_SEGMENTS.has(seg)))
  const cmd = ["fd"]
  if (hidden) cmd.push("-H", "--exclude=.env*")
  if (noIgnore) cmd.push("-I")
  for (const t of types) cmd.push("-t", t)
  cmd.push(...extra)
  for (const ex of excludes) cmd.push("-E", ex)
  if (nameGlobs.length) {
    cmd.push("-g", nameGlobs[0].insensitive ? "-i" : "-s")
    for (const n of nameGlobs.slice(1)) cmd.push("--and", n.glob)
  }
  if (!(paths.length === 1 && paths[0] === ".")) {
    for (const p of paths) cmd.push("--search-path", p)
  }
  if (nameGlobs.length) {
    if (nameGlobs[0].glob.startsWith("-")) cmd.push("--")
    cmd.push(nameGlobs[0].glob)
  }
  return cmd
}

function translateRecursiveGrepToRg(exe: string, args: string[]): string[] | null {
  if (!isRecursiveGrep(args)) return null
  let mode = exe === "fgrep" ? "fixed" : exe === "egrep" ? "ere" : "bre"
  const patterns: string[] = []
  const paths: string[] = []
  const includes: string[] = []
  const excludes: string[] = []
  const excludeDirs: string[] = []
  const flags: string[] = []
  let follow = false
  let afterDash = false
  let i = 0

  const addFlag = (f: string) => {
    if (!flags.includes(f)) flags.push(f)
  }

  while (i < args.length) {
    const tok = args[i]
    if (afterDash || !tok.startsWith("-") || tok === "-") {
      paths.push(tok)
    } else if (tok === "--") {
      afterDash = true
    } else if (tok.startsWith("--")) {
      const eq = tok.indexOf("=")
      const opt = eq >= 0 ? tok.slice(0, eq) : tok
      const hasVal = eq >= 0
      let val = eq >= 0 ? tok.slice(eq + 1) : ""
      if (opt in GREP_MODE_FLAGS) {
        mode = GREP_MODE_FLAGS[opt]
      } else if (opt === "--recursive") {
        // no-op
      } else if (opt === "--dereference-recursive") {
        follow = true
      } else if (opt in GREP_BOOL_FLAGS) {
        addFlag(GREP_BOOL_FLAGS[opt])
      } else if (opt in GREP_NUM_FLAGS || ["--regexp", "--include", "--exclude", "--exclude-dir"].includes(opt)) {
        if (!hasVal) {
          if (i + 1 >= args.length) return null
          i++
          val = args[i]
        }
        if (opt in GREP_NUM_FLAGS) {
          if (!/^\d+$/.test(val)) return null
          flags.push(GREP_NUM_FLAGS[opt], val)
        } else if (opt === "--regexp") patterns.push(val)
        else if (opt === "--include") includes.push(val)
        else if (opt === "--exclude") excludes.push(val)
        else excludeDirs.push(val)
      } else {
        return null
      }
    } else {
      const body = tok.slice(1)
      for (let j = 0; j < body.length; j++) {
        const ch = body[j]
        if (ch in GREP_MODE_FLAGS) {
          mode = GREP_MODE_FLAGS[ch]
        } else if (ch === "r" || ch === "I") {
          // no-op
        } else if (ch === "R") {
          follow = true
        } else if (ch in GREP_BOOL_FLAGS) {
          addFlag(GREP_BOOL_FLAGS[ch])
        } else if (ch === "e" || ch in GREP_NUM_FLAGS) {
          let val = body.slice(j + 1)
          if (!val) {
            if (i + 1 >= args.length) return null
            i++
            val = args[i]
          }
          if (ch === "e") patterns.push(val)
          else if (/^\d+$/.test(val)) flags.push(GREP_NUM_FLAGS[ch], val)
          else return null
          break
        } else {
          return null
        }
      }
    }
    i++
  }

  if (!patterns.length) {
    if (!paths.length) return null
    patterns.push(paths.shift()!)
  }
  if ([...paths, ...includes].some(isEnvTarget)) return null
  if (patterns.some((p) => (mode === "bre" && BRE_UNSAFE_RE.test(p)) || (mode === "ere" && ERE_UNSAFE_RE.test(p)))) return null

  const hidden = paths.some(hasHiddenSegment) || includes.some((g) => g.startsWith(".") || g.includes("/."))
  const noIgnore = paths.some((p) => p.split("/").some((seg) => IGNORED_PATH_SEGMENTS.has(seg)))
  const cmd = ["rg"]
  if (mode === "fixed") cmd.push("-F")
  if (follow) cmd.push("-L")
  if (hidden) cmd.push("--hidden", "-g", "!.env*")
  if (noIgnore) cmd.push("--no-ignore")
  cmd.push(...flags)
  if (includes.length) {
    if (includes.every((g) => !g.includes("/") && !g.includes(":"))) {
      for (const g of includes) cmd.push("--type-add", `inc:${g}`)
      cmd.push("-t", "inc")
    } else {
      for (const g of includes) cmd.push("-g", g)
    }
  }
  for (const g of excludes) cmd.push("-g", `!${g}`)
  for (const d of excludeDirs) {
    const cleaned = d.replace(/^\/+|\/+$/g, "")
    if (cleaned) cmd.push("-g", `!${cleaned}/`)
  }

  const cleanPaths = paths.length === 1 && paths[0] === "." ? [] : paths
  if (patterns.length > 1 || patterns.some((p) => p.startsWith("-"))) {
    for (const pat of patterns) cmd.push("-e", pat)
  } else {
    cmd.push(patterns[0])
  }
  if (cleanPaths.some((p) => p.startsWith("-") && p !== "-")) cmd.push("--")
  cmd.push(...cleanPaths)
  return cmd
}

function rewriteStages(command: string): [string, boolean] {
  if (SUBSHELL_TOKENS.some((s) => command.includes(s))) return [command, false]
  const unquoted = stripQuoted(command)
  const spans: [number, number][] = []
  let start = 0
  let i = 0
  const n = unquoted.length
  while (i < n) {
    if (["|", "&", ";", "\n"].includes(unquoted[i])) {
      spans.push([start, i])
      i += i + 1 < n && ["||", "&&"].includes(unquoted.slice(i, i + 2)) ? 2 : 1
      start = i
    } else {
      i++
    }
  }
  spans.push([start, n])

  const out: string[] = []
  let last = 0
  let changed = false
  for (const [s, e] of spans) {
    const raw = command.slice(s, e)
    if (!raw.trim() || raw.includes("$")) continue
    const unq = unquoted.slice(s, e).replace(/\s*2>\s*\/dev\/null\b/g, "")
    if (unq.includes(">") || unq.includes("<")) continue
    const tokens = shlexSplit(raw.replace(/\s*2>\s*\/dev\/null\b/g, "").trim())
    if (!tokens || !tokens.length) continue
    const [exe, args] = unwrapStage(tokens)
    const head = basename(tokens[0])
    const rewritten =
      exe === "find" && head === "find"
        ? translateFindToFd(args)
        : GREP_CMDS.has(exe) && GREP_CMDS.has(head)
          ? translateRecursiveGrepToRg(exe, args)
          : null
    if (!rewritten) continue
    const leadWs = raw.length - raw.trimStart().length
    const trailWs = raw.length - raw.trimEnd().length
    out.push(command.slice(last, s + leadWs), shlexJoin(rewritten))
    last = e - trailWs
    changed = true
  }
  if (!changed) return [command, false]
  out.push(command.slice(last))
  return [out.join(""), true]
}

function readerStageReason(stage: string[]): string | null {
  const [exe, args] = unwrapStage(stage)
  if (!exe) return null
  if (exe === "head") return READ_TOOL_ERROR
  if (exe === "tail" && !args.some((a) => FOLLOW_FLAGS.has(a))) return READ_TOOL_ERROR
  if (exe === "sed" && isSedPrint(args)) return READ_TOOL_ERROR
  return null
}

function checkPipeline(pipeline: string[][], hasRedir: boolean): string | null {
  if (!pipeline.length || hasRedir) return null
  for (const stage of pipeline) {
    const reason = readerStageReason(stage)
    if (reason) return reason
  }
  const [exe, args] = unwrapStage(pipeline[0])
  if (!exe) return null
  const tailExes = new Set(pipeline.slice(1).map((s) => unwrapStage(s)[0]))
  const limitOnly = !tailExes.size || [...tailExes].every((e) => READ_LIMITERS.has(e))

  if (limitOnly) {
    if (exe === "cat" && hasOperands(args, new Set()) && !args.some((a) =>
      ["-A", "-v", "-e", "-E", "-t", "-T", "--show-all", "--show-nonprinting"].includes(a))) {
      return READ_TOOL_ERROR
    }
    if (["nl", "bat", "less", "more"].includes(exe) && hasOperands(args, new Set(["-n", "-w", "-s", "-b", "-l"]))) {
      return READ_TOOL_ERROR
    }
    if (exe === "awk" && isAwkRead(args)) {
      return READ_TOOL_ERROR
    }
  }

  if (exe === "find" || exe === "fd") {
    const execTarget = findExecGrep(exe, args)
    if (execTarget) return `Use rg directly instead of ${exe} exec ${execTarget}.`
    if (pipeline.length >= 2) {
      const xargsTarget = xargsInspectTarget(pipeline[1])
      if (xargsTarget) {
        if (GREP_CMDS.has(xargsTarget)) return `Use rg directly instead of ${exe} | xargs ${xargsTarget}.`
        return `Use fd and parallel read calls instead of ${exe} | xargs ${xargsTarget}.`
      }
    }
    if (exe === "find" && limitOnly && !args.some((a) => FIND_ONLY_FLAGS.has(a) || a.startsWith("-newer")) && !argsTargetEnv(args)) {
      return "Use fd instead of plain find (fd is faster and respects .gitignore)."
    }
  }

  if (GREP_CMDS.has(exe) && isRecursiveGrep(args) && !argsTargetEnv(args)) {
    return "Use rg instead of recursive grep (rg skips .gitignore/vendor/node_modules)."
  }
  return null
}

function checkLoops(command: string): string | null {
  const unquoted = stripQuoted(command)
  LOOP_RE.lastIndex = 0
  for (const m of unquoted.matchAll(LOOP_RE)) {
    const body = m[1]
    const cleaned = body.replace(/\(\([^)]*\)\)|\[\[[^\]]*\]\]|2>\s*(?:\/dev\/null|&1)/g, "")
    if (cleaned.includes(">") || AFTER_DONE_REDIR_RE.test(unquoted.slice((m.index ?? 0) + m[0].length))) continue
    if (LOOP_INSPECT_CMD_RE.test(body) && !/\bsed\b[^\n]*\s-i\b/.test(body)) {
      return "Do not read files in a shell loop; emit parallel read calls in one turn."
    }
    if (LOOP_GREP_CMD_RE.test(body)) return "Do not run grep in a shell loop; use rg directly."
  }
  return null
}

function checkAllClauses(command: string, skipRewritable = false): string | null {
  const tokens = tokenize(command)
  if (tokens === null) return null
  const clauses = splitClauses(tokens)
  if (clauses === null) return null
  for (const { pipeline, hasRedir } of clauses) {
    const reason = checkPipeline(pipeline, hasRedir)
    if (reason) {
      if (skipRewritable && (
        reason.startsWith("Use fd instead of plain find") ||
        reason.startsWith("Use rg instead of recursive grep")
      )) continue
      return reason
    }
  }
  return null
}

export type BashGuardResult =
  | { decision: "allow"; command?: string }
  | { decision: "deny"; reason: string }

export function evaluate(command: string, cwd: string): BashGuardResult {
  const [stripped, cdChanged] = stripRedundantCd(command, cwd)
  const loopReason = checkLoops(stripped)
  if (loopReason) return { decision: "deny", reason: loopReason }
  const preReason = checkAllClauses(stripped, true)
  if (preReason) return { decision: "deny", reason: preReason }
  const [rewritten, stageChanged] = rewriteStages(stripped)
  const postReason = checkAllClauses(rewritten)
  if (postReason) return { decision: "deny", reason: postReason }
  if (stageChanged || cdChanged) return { decision: "allow", command: rewritten }
  return { decision: "allow" }
}

export default {
  id: "bash-guard",
  async setup(ctx: any) {
    const workspace = (): string => {
      const dir = ctx?.location?.directory ?? ctx?.location?.project?.canonical ?? process.cwd()
      try {
        return realpathSync(dir)
      } catch {
        return dir
      }
    }

    await ctx.tool.hook("execute.before", async (event: any) => {
      try {
        if (event?.tool !== "shell") return
        const command = event.input?.command
        if (typeof command !== "string" || !command.trim()) return
        const cwd = typeof event.input?.workdir === "string" && event.input.workdir
          ? event.input.workdir
          : workspace()
        const result = evaluate(command, cwd)
        if (result.decision === "deny") throw new Denied(result.reason)
        if (result.command !== undefined && result.command !== command) {
          event.input.command = result.command
        }
      } catch (e) {
        if (e instanceof Denied) throw e
        /* fail open on internal errors */
      }
    })
  },
}
