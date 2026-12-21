#!/usr/bin/env bun
/**
 * Snapshot hook ported from ~/.gemini/config/hooks/snapshot.py.
 *
 * Before a destructive shell command or a file overwrite runs, copy the targets
 * into ~/.cache/opencode-backups with a manifest. Prunes snapshots older than 14 days.
 */
import {
  copyFileSync,
  existsSync,
  globSync,
  lstatSync,
  mkdirSync,
  readdirSync,
  readlinkSync,
  realpathSync,
  rmSync,
  statSync,
  symlinkSync,
  unlinkSync,
  writeFileSync,
} from "node:fs"
import { homedir } from "node:os"
import { basename, dirname, join, normalize, relative, sep } from "node:path"
import { spawnSync } from "node:child_process"
import { resolveFrom, shlexSplit, splitSegments } from "./lib/shell.ts"

const MAX_AGE_DAYS = 14
const PRUNE_INTERVAL_SECS = 3600
const MAX_FILE_BYTES = 50 * 1024 * 1024
const MAX_TOTAL_BYTES = 200 * 1024 * 1024
const MAX_FILES = 2000
const SKIP_DIRS = new Set([".git", "node_modules", ".next", "dist", ".venv", "target"])
const REDIRECT_RE = /(?:^|[^<])(?:>>|>\||>)\s*(?:"([^"]+)"|'([^']+)'|([^\s>&|;]+))/g
const ENV_ASSIGN_RE = /^[A-Za-z_][A-Za-z0-9_]*=/

export function backupRoot(): string {
  const override = process.env.OPENCODE_BACKUP_ROOT
  return normalize(override && override.trim() ? override : join(homedir(), ".cache", "opencode-backups"))
}

function tokenize(cmd: string): string[] {
  return shlexSplit(cmd) ?? cmd.split(/\s+/).filter(Boolean)
}

function resolveTarget(raw: string, cwd: string): string {
  let cleaned = raw.trim()
  while (cleaned && (cleaned[0] === "'" || cleaned[0] === '"')) cleaned = cleaned.slice(1)
  while (cleaned && (cleaned[cleaned.length - 1] === "'" || cleaned[cleaned.length - 1] === '"')) cleaned = cleaned.slice(0, -1)
  return resolveFrom(cleaned, cwd)
}

function expandTarget(raw: string, workdir: string): string[] {
  const p = resolveTarget(raw, workdir)
  if (/[?*[]/.test(p)) {
    try {
      const matches = globSync(p)
      return matches.map((m) => normalize(m))
    } catch {
      return [p]
    }
  }
  return [p]
}

function lexists(p: string): boolean {
  try {
    lstatSync(p)
    return true
  } catch {
    return false
  }
}

function isDirectory(p: string): boolean {
  try {
    return statSync(p).isDirectory()
  } catch {
    return false
  }
}

function isInsideBackupRoot(path: string): boolean {
  const norm = normalize(path)
  const root = backupRoot()
  const roots = new Set([normalize(root)])
  try {
    roots.add(realpathSync(root))
  } catch {
    /* not created yet */
  }
  return [...roots].some((r) => norm === r || norm.startsWith(r + sep))
}

function logError(exc: unknown): void {
  try {
    const root = backupRoot()
    mkdirSync(root, { recursive: true, mode: 0o700 })
    const stamp = new Date().toISOString().replace("T", " ").slice(0, 19)
    writeFileSync(join(root, "errors.log"), `[${stamp}] ${exc instanceof Error ? exc.stack ?? exc.message : String(exc)}\n`, { flag: "a" })
  } catch {
    /* nothing to do */
  }
}

function operandsOnly(args: string[]): string[] {
  const out: string[] = []
  let afterDash = false
  for (const a of args) {
    if (!afterDash && a === "--") {
      afterDash = true
      continue
    }
    if (afterDash || !a.startsWith("-")) out.push(a)
  }
  return out
}

function gitDirtyTargets(cwd: string, includeIgnored = false): string[] {
  const top = spawnSync("git", ["-C", cwd, "rev-parse", "--show-toplevel"], {
    encoding: "utf8",
    timeout: 3000,
  })
  if (top.status !== 0) return []
  const repoRoot = top.stdout.trim()
  const cmd = ["-C", repoRoot, "status", "--porcelain=v1", "-z"]
  if (includeIgnored) cmd.push("--ignored")
  const res = spawnSync("git", cmd, { encoding: "utf8", timeout: 3000 })
  if (res.status !== 0) return []
  const targets: string[] = []
  const entries = res.stdout.split("\0")
  let i = 0
  while (i < entries.length) {
    const entry = entries[i]
    i++
    if (entry.length <= 3) continue
    const status = entry.slice(0, 2)
    targets.push(normalize(join(repoRoot, entry.slice(3))))
    if (status.includes("R") || status.includes("C")) i++
  }
  return targets
}

export function collectTargets(cmd: string, cwd: string): { targets: string[]; label: string } {
  const targets: string[] = []
  const labels: string[] = []
  let workdir = cwd

  for (const seg of splitSegments(cmd)) {
    REDIRECT_RE.lastIndex = 0
    for (const match of seg.matchAll(REDIRECT_RE)) {
      const rawDest = match[1] ?? match[2] ?? match[3]
      if (!rawDest || rawDest === "/dev/null") continue
      const p = resolveTarget(rawDest, workdir)
      if (lexists(p)) {
        targets.push(p)
        labels.push("redirect")
      }
    }

    let tokens = tokenize(seg)
    while (tokens.length && ENV_ASSIGN_RE.test(tokens[0])) tokens = tokens.slice(1)
    if (!tokens.length) continue
    const prog = basename(tokens[0])
    const args = tokens.slice(1)

    if (prog === "cd" && args.length) {
      workdir = resolveTarget(args[0], workdir)
      continue
    }

    if (["rm", "trash", "rimraf"].includes(prog)) {
      for (const a of operandsOnly(args)) targets.push(...expandTarget(a, workdir))
      labels.push(prog)
    } else if (prog === "mv") {
      const operands = operandsOnly(args)
      if (operands.length >= 2) {
        const dst = resolveTarget(operands[operands.length - 1], workdir)
        const dstIsDir = isDirectory(dst)
        for (const src of operands.slice(0, -1)) {
          for (const srcPath of expandTarget(src, workdir)) {
            targets.push(srcPath)
            if (dstIsDir) {
              const overwritten = join(dst, basename(srcPath))
              if (lexists(overwritten)) targets.push(overwritten)
            }
          }
        }
        if (lexists(dst) && !dstIsDir) targets.push(dst)
      }
      labels.push("mv")
    } else if (prog === "find" && args.includes("-delete")) {
      const roots = args.filter((a) => !a.startsWith("-"))
      targets.push(resolveTarget(roots[0] ?? ".", workdir))
      labels.push("find-delete")
    } else if (prog === "git" && args.length) {
      let gitCwd = workdir
      let rest = args
      while (rest.length >= 2 && rest[0] === "-C") {
        gitCwd = resolveTarget(rest[1], gitCwd)
        rest = rest.slice(2)
      }
      if (!rest.length) continue
      const sub = rest[0]
      const subArgs = rest.slice(1)
      const destructive =
        (sub === "reset" && subArgs.includes("--hard")) ||
        sub === "restore" ||
        (sub === "checkout" && subArgs.includes("--")) ||
        (sub === "clean" && subArgs.some((a) => a.startsWith("-") && a.includes("f")))
      if (destructive) {
        const includeIgnored = sub === "clean" && subArgs.some((a) => a.startsWith("-") && a.toLowerCase().includes("x"))
        targets.push(...gitDirtyTargets(gitCwd, includeIgnored))
        labels.push(`git-${sub}`)
      }
    }
  }

  const uniqueLabels = [...new Set(labels)]
  const label = uniqueLabels.join("-").slice(0, 40) || "cmd"
  return { targets: [...new Set(targets)], label }
}

function pruneOldBackups(): void {
  const root = backupRoot()
  if (!existsSync(root)) return
  const marker = join(root, ".last_prune")
  const now = Date.now()
  try {
    const mtime = statSync(marker).mtimeMs
    if (now - mtime < PRUNE_INTERVAL_SECS * 1000) return
  } catch {
    /* first run */
  }
  const cutoff = now - MAX_AGE_DAYS * 86400 * 1000
  for (const entry of readdirSync(root, { withFileTypes: true })) {
    if (entry.name === "errors.log" || entry.name === ".last_prune") continue
    try {
      const full = join(root, entry.name)
      if (lstatSync(full).mtimeMs < cutoff) {
        if (entry.isDirectory()) rmSync(full, { recursive: true, force: true })
        else unlinkSync(full)
      }
    } catch {
      /* ignore individual entries */
    }
  }
  try {
    writeFileSync(marker, "")
  } catch {
    /* ignore */
  }
}

function pad2(n: number): string {
  return String(n).padStart(2, "0")
}

function dayStamp(d: Date): string {
  return `${d.getFullYear()}${pad2(d.getMonth() + 1)}${pad2(d.getDate())}`
}

function clockStamp(d: Date): string {
  return `${pad2(d.getHours())}${pad2(d.getMinutes())}${pad2(d.getSeconds())}`
}

export function backupTargets(
  targets: string[],
  cwd: string,
  label: string,
  meta: Record<string, unknown> = {},
): string | null {
  const existing = targets.filter((t) => lexists(t) && !isInsideBackupRoot(t))
  if (!existing.length) return null

  pruneOldBackups()
  const root = backupRoot()
  const now = new Date()
  const day = dayStamp(now)
  const clock = clockStamp(now)
  const stamp = `${day}-${clock}`
  const project = basename(normalize(cwd) || "root").replace(/[^A-Za-z0-9._-]+/g, "_").slice(0, 32) || "root"
  const baseRoot = join(root, `${day}-${project}`, `${clock}-${process.pid}-${label}`)
  let destRoot = baseRoot
  for (let n = 1; existsSync(destRoot); n++) destRoot = `${baseRoot}-${n}`
  const filesRoot = join(destRoot, "files")
  mkdirSync(root, { recursive: true, mode: 0o700 })
  mkdirSync(filesRoot, { recursive: true })

  let totalBytes = 0
  let totalFiles = 0
  const copied: string[] = []
  const skipped: { path?: string; reason?: string }[] = []
  let truncated = false
  let complete = false

  const copyOne = (src: string, dst: string) => {
    if (totalFiles >= MAX_FILES || totalBytes >= MAX_TOTAL_BYTES) {
      truncated = true
      return
    }
    mkdirSync(dirname(dst), { recursive: true })
    if (lstatSync(src).isSymbolicLink()) {
      if (lexists(dst)) unlinkSync(dst)
      symlinkSync(readlinkSync(src), dst)
      copied.push(src)
      totalFiles++
      return
    }
    const size = statSync(src).size
    if (size > MAX_FILE_BYTES || totalBytes + size > MAX_TOTAL_BYTES) {
      skipped.push({ path: src, reason: "size_limit" })
      return
    }
    copyFileSync(src, dst)
    copied.push(src)
    totalBytes += size
    totalFiles++
  }

  try {
    for (const src of existing) {
      if (totalFiles >= MAX_FILES || totalBytes >= MAX_TOTAL_BYTES) {
        truncated = true
        break
      }
      const rel = src.startsWith(cwd + sep) ? relative(cwd, src) : src.replace(/^\/+/, "")
      const dst = join(filesRoot, rel)
      try {
        const st = lstatSync(src)
        if (st.isDirectory() && !st.isSymbolicLink()) {
          let count = 0
          let budgetHit = false
          let fileCap = false
          const walk = (dir: string) => {
            if (totalFiles >= MAX_FILES || totalBytes >= MAX_TOTAL_BYTES) {
              budgetHit = true
              return
            }
            for (const entry of readdirSync(dir, { withFileTypes: true })) {
              const full = join(dir, entry.name)
              if (entry.isDirectory()) {
                if (!SKIP_DIRS.has(entry.name)) walk(full)
                continue
              }
              if (!entry.isFile()) continue
              if (totalFiles >= MAX_FILES) {
                fileCap = true
                return
              }
              const size = statSync(full).size
              if (size > MAX_FILE_BYTES || totalBytes + size > MAX_TOTAL_BYTES) {
                budgetHit = true
                continue
              }
              copyOne(full, join(dst, relative(src, full)))
              count++
            }
          }
          walk(src)
          budgetHit = budgetHit || totalFiles >= MAX_FILES
          let note = `${src}/ (${count} files)`
          if (budgetHit) note += " PARTIAL"
          copied.push(note)
          if (fileCap || budgetHit) skipped.push({ path: `${src}/`, reason: "cap" })
        } else {
          copyOne(src, dst)
        }
      } catch (e) {
        skipped.push({ path: src, reason: e instanceof Error ? e.constructor.name : "Error" })
      }
    }
    complete = true
  } finally {
    const manifest = {
      timestamp: stamp,
      cwd,
      label,
      complete,
      truncated,
      copied_count: copied.length,
      skipped,
      targets: existing,
      ...meta,
    }
    writeFileSync(join(destRoot, "manifest.json"), JSON.stringify(manifest, null, 2))
  }
  return destRoot
}

function patchPaths(patchText: string): string[] {
  const out: string[] = []
  const re = /^\*\*\* (?:Add|Update|Delete) File: (.+)$|^\*\*\* Move to: (.+)$/gm
  for (const m of patchText.matchAll(re)) {
    const p = (m[1] ?? m[2] ?? "").trim()
    if (p) out.push(p)
  }
  return out
}

function handleTool(tool: string, input: any, cwd: string): void {
  if (tool === "shell") {
    const cmd = input?.command
    if (typeof cmd !== "string" || !cmd.trim()) return
    const shellCwd = typeof input?.workdir === "string" && input.workdir
      ? resolveTarget(input.workdir, cwd)
      : cwd
    const { targets, label } = collectTargets(cmd, shellCwd)
    if (targets.length) backupTargets(targets, shellCwd, label, { tool, command: cmd })
    return
  }
  if (tool === "write" || tool === "edit" || tool === "patch") {
    const rawPaths = tool === "patch"
      ? (typeof input?.patchText === "string" ? patchPaths(input.patchText) : [])
      : [input?.path ?? input?.filePath].filter((p: unknown): p is string => typeof p === "string" && Boolean(p))
    const targets = rawPaths.map((p) => resolveTarget(p, cwd)).filter(lexists)
    if (targets.length) {
      const unique = [...new Set(targets)]
      backupTargets(unique, cwd, tool, { tool })
    }
  }
}

export default {
  id: "snapshot",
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
        if (!event?.tool) return
        handleTool(event.tool, event.input, workspace())
      } catch (exc) {
        logError(exc)
      }
    })
  },
}
