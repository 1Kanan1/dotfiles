#!/usr/bin/env bun
/**
 * Safety guard ported from ~/.gemini/config/hooks/env_guard.py.
 *
 * Blocks .env access, .git writes, environment dumps, unexcluded hidden/recursive
 * searches and force-pushes; asks before git push, hard reset, and publish/deploy.
 */

import { basename, normalize, sep } from "node:path"
import { realpathSync } from "node:fs"
import { Denied, shlexSplit, splitSegments } from "./lib/shell.ts"

const REDIRECT_RE = /(?:&>>|&>|>>|<<|<>|>\||>&|>|<)/
const SUBSHELL_RE = /\$\(([^()]*)\)|`([^`]*)`/g
const ENV_WILDCARD_RE = /(?:^|\/)\.env\*/

const SHELLS = new Set(["sh", "bash", "zsh", "dash", "ksh", "ash", "fish"])
const WRAPPERS = new Set(["env", "command", "exec", "nohup", "time"])
const SEARCH_BINS = new Set(["rg", "grep", "egrep", "fgrep", "ag"])
const GIT_VALUE_FLAGS = new Set(["-C", "-c", "--git-dir", "--work-tree", "--namespace", "--exec-path", "--config-env"])

const PUBLISH_SUBCOMMANDS: Record<string, Set<string>> = {
  npm: new Set(["publish", "unpublish", "dist-tag", "owner"]),
  pnpm: new Set(["publish", "unpublish", "deploy"]),
  bun: new Set(["publish", "unpublish"]),
  yarn: new Set(["publish", "unpublish"]),
  cargo: new Set(["publish", "yank"]),
  deno: new Set(["publish"]),
  uv: new Set(["publish"]),
  poetry: new Set(["publish"]),
  twine: new Set(["upload"]),
  gcloud: new Set(["deploy"]),
  vercel: new Set(["deploy"]),
  netlify: new Set(["deploy"]),
  flyctl: new Set(["deploy"]),
  fly: new Set(["deploy"]),
  terraform: new Set(["apply", "destroy"]),
  pulumi: new Set(["up", "destroy"]),
  kubectl: new Set(["apply", "delete", "drain", "cordon"]),
  wrangler: new Set(["deploy", "publish"]),
}

const PUBLISH_PAIRS: Record<string, Set<string>> = {
  "gcloud app": new Set(["deploy", "delete"]),
  "gcloud functions": new Set(["deploy", "delete"]),
  "doctl apps": new Set(["create", "delete"]),
  "doctl databases": new Set(["create", "delete"]),
  "aws s3": new Set(["sync", "rm"]),
  "aws ec2": new Set(["terminate-instances"]),
  heroku: new Set(["run", "destroy"]),
}

function stripQuotes(raw: string): string {
  let out = raw.trim()
  while (out && (out[0] === "'" || out[0] === '"')) out = out.slice(1)
  while (out && (out[out.length - 1] === "'" || out[out.length - 1] === '"')) out = out.slice(0, -1)
  return out
}

export function isProtectedEnvPath(raw: string): boolean {
  const cleaned = stripQuotes(raw).replace(/\/+$/, "")
  const name = basename(cleaned)
  if (!name || name.endsWith(".example")) return false
  return name === ".env" || name.startsWith(".env.")
}

export function isGitInternalPath(raw: string): boolean {
  return normalize(stripQuotes(raw)).split(sep).includes(".git")
}

function tokenize(cmd: string): string[] {
  return shlexSplit(cmd) ?? cmd.split(/\s+/).filter(Boolean)
}

function unwrapNested(cmd: string): string[] {
  const nested: string[] = []
  SUBSHELL_RE.lastIndex = 0
  for (const m of cmd.matchAll(SUBSHELL_RE)) {
    const inner = m[1] ?? m[2]
    if (inner) nested.push(inner)
  }
  for (const seg of splitSegments(cmd)) {
    const tokens = tokenize(seg)
    if (!tokens.length) continue
    const prog = basename(tokens[0])
    const args = tokens.slice(1)
    if (prog === "eval" && args.length) {
      nested.push(args.join(" "))
    } else if (SHELLS.has(prog) && args.includes("-c")) {
      const idx = args.indexOf("-c")
      if (idx + 1 < args.length) nested.push(args[idx + 1])
    }
  }
  return nested
}

function gitSubcommand(args: string[]): { sub: string; rest: string[] } | null {
  let i = 0
  while (i < args.length) {
    if (GIT_VALUE_FLAGS.has(args[i])) {
      i += 2
      continue
    }
    if (args[i].startsWith("-")) {
      i++
      continue
    }
    return { sub: args[i], rest: args.slice(i + 1) }
  }
  return null
}

function checkPublish(prog: string, args: string[]): string | null {
  const posArgs = args.filter((a) => !a.startsWith("-"))
  const subs = new Set(PUBLISH_SUBCOMMANDS[prog] ?? [])
  for (const s of PUBLISH_PAIRS[prog] ?? []) subs.add(s)
  for (let idx = 0; idx < posArgs.length; idx++) {
    const arg = posArgs[idx]
    const nextArg = posArgs[idx + 1] ?? ""
    for (const key of [`${prog} ${arg}`, `${prog} ${arg} ${nextArg}`.trim()]) {
      for (const s of PUBLISH_PAIRS[key] ?? []) subs.add(s)
    }
  }
  if (!subs.size) return null
  for (const arg of posArgs) {
    if (subs.has(arg)) return `\`${prog} ${arg}\` publishes or deploys to a remote and cannot be undone locally.`
  }
  return null
}

export type ShellVerdict = { decision: "deny" | "ask"; reason: string }

export function checkShellCommand(cmd: string, depth = 0): ShellVerdict | null {
  if (depth > 3) return null
  let askHit: ShellVerdict | null = null

  for (const inner of unwrapNested(cmd)) {
    const res = checkShellCommand(inner, depth + 1)
    if (res) {
      if (res.decision === "deny") return res
      askHit = askHit ?? res
    }
  }

  for (const seg of splitSegments(cmd)) {
    const tokens = tokenize(seg)
    if (!tokens.length) continue

    const first = basename(tokens[0])
    if (first === "printenv") return { decision: "deny", reason: "Blocked by guard: `printenv` exposes environment secrets." }

    let idx = 0
    let sawEnv = false
    while (idx < tokens.length && (
      (tokens[idx].includes("=") && !tokens[idx].startsWith("-")) ||
      WRAPPERS.has(basename(tokens[idx]))
    )) {
      if (basename(tokens[idx]) === "env") sawEnv = true
      idx++
    }
    if (idx >= tokens.length) {
      if (sawEnv) return { decision: "deny", reason: "Blocked by guard: bare `env` exposes environment secrets." }
      continue
    }

    const prog = basename(tokens[idx])
    const args = tokens.slice(idx + 1)
    if (prog === "printenv") return { decision: "deny", reason: "Blocked by guard: `printenv` exposes environment secrets." }

    if (SEARCH_BINS.has(prog)) {
      const excludesEnv = args.some((a) => a.includes(".env*") && (a.includes("exclude") || a.includes("!")))
      if (["grep", "egrep", "fgrep"].includes(prog)) {
        const isRecursive = args.some((a) =>
          ["-r", "-R", "--recursive"].includes(a) ||
          (a.startsWith("-") && !a.startsWith("--") && (a.includes("r") || a.includes("R"))))
        if (isRecursive && !excludesEnv) {
          return { decision: "deny", reason: "Blocked by guard: recursive grep without --exclude='.env*'." }
        }
      }
      if (prog === "rg") {
        if (args.some((a) => a === "--hidden" || a === "-.") && !excludesEnv) {
          return { decision: "deny", reason: "Blocked by guard: rg --hidden without --glob '!.env*'." }
        }
      }
    }

    for (const tok of tokens) {
      for (const rawPart of tok.split(REDIRECT_RE)) {
        const part = rawPart.trim()
        if (!part) continue
        if (ENV_WILDCARD_RE.test(part) && !["exclude", "!"].some((ex) => tok.includes(ex))) {
          return { decision: "deny", reason: `Blocked by guard: wildcard targeting .env (${part}).` }
        }
        if (isProtectedEnvPath(part)) {
          return { decision: "deny", reason: `Blocked by guard: access to ${part} is denied (only *.example is allowed).` }
        }
      }
    }

    if (prog === "git") {
      const parsed = gitSubcommand(args)
      if (parsed) {
        const { sub, rest } = parsed
        if (sub === "push") {
          if (rest.some((t) => t === "--force" || t === "-f")) {
            return { decision: "deny", reason: "Force push blocked. Use --force-with-lease if genuinely required." }
          }
          if (rest.some((t) => t.startsWith("+"))) {
            return { decision: "deny", reason: "Force push (+refspec) blocked. Use --force-with-lease if genuinely required." }
          }
          if (rest.some((t) => t === "--delete" || t === "-d")) {
            return { decision: "deny", reason: "Deleting a remote branch is blocked." }
          }
          askHit = askHit ?? { decision: "ask", reason: "`git push` writes to a remote and cannot be undone by snapshots." }
        } else if (sub === "reset" && rest.includes("--hard")) {
          askHit = askHit ?? { decision: "ask", reason: "`git reset --hard` discards local changes." }
        }
      }
    }

    const pubReason = checkPublish(prog, args)
    if (pubReason) askHit = askHit ?? { decision: "ask", reason: pubReason }
  }

  return askHit
}

export function patchPaths(patchText: string): string[] {
  const out: string[] = []
  const re = /^\*\*\* (?:Add|Update|Delete) File: (.+)$|^\*\*\* Move to: (.+)$/gm
  for (const m of patchText.matchAll(re)) {
    const p = (m[1] ?? m[2] ?? "").trim()
    if (p) out.push(p)
  }
  return out
}

export function toolPaths(tool: string, input: any): string[] {
  if (tool === "patch") {
    const patchText = input?.patchText ?? input?.patch
    return typeof patchText === "string" ? patchPaths(patchText) : []
  }
  if (!["read", "write", "edit"].includes(tool)) return []
  const p = input?.path ?? input?.filePath ?? input?.TargetFile ?? input?.AbsolutePath
  return typeof p === "string" && p ? [p] : []
}

export default {
  id: "env-guard",
  async setup(ctx: any) {
    const workspace = (): string => {
      const dir = ctx?.location?.directory ?? ctx?.location?.project?.canonical ?? process.cwd()
      try {
        return realpathSync(dir)
      } catch {
        return dir
      }
    }

    async function decidePaths(tool: string, input: any): Promise<ShellVerdict | null> {
      const paths = toolPaths(tool, input)
      for (const p of paths) {
        if (isProtectedEnvPath(p)) {
          return { decision: "deny", reason: `Blocked by guard: ${p} is protected (only *.example is allowed).` }
        }
        if ((tool === "write" || tool === "edit" || tool === "patch") && isGitInternalPath(p)) {
          return { decision: "deny", reason: `Blocked by guard: writing inside .git (${p}) is denied.` }
        }
      }
      return null
    }

    try {
      await ctx.permission.hook("evaluate", async (event: any) => {
        try {
          if (event?.action !== "shell") return
          const resources: string[] = Array.isArray(event.resources) ? event.resources : []
          const verdicts = resources
            .filter((r): r is string => typeof r === "string" && Boolean(r.trim()))
            .map((r) => checkShellCommand(r))
            .filter((v): v is ShellVerdict => v !== null)
          const deny = verdicts.find((v) => v.decision === "deny")
          if (deny) {
            event.effect = "deny"
            event.message = deny.reason
            return
          }
          const ask = verdicts.find((v) => v.decision === "ask")
          if (ask && event.effect === "allow") {
            event.effect = "ask"
            event.message = ask.reason
            return
          }
        } catch {
          /* fail open: a guard bug must not lock the user out */
        }
      })
    } catch {
      /* older plugin API without permission.hook */
    }

    await ctx.tool.hook("execute.before", async (event: any) => {
      try {
        const tool = event?.tool
        if (typeof tool !== "string") return
        if (tool === "shell") {
          const command = event.input?.command
          if (typeof command !== "string" || !command.trim()) return
          const verdict = checkShellCommand(command)
          if (verdict?.decision === "deny") throw new Denied(verdict.reason)
          return
        }
        const pathVerdict = await decidePaths(tool, event.input)
        if (pathVerdict?.decision === "deny") throw new Denied(pathVerdict.reason)
      } catch (e) {
        if (e instanceof Denied) throw e
        /* fail open on internal errors */
      }
    })
    void workspace
  },
}
