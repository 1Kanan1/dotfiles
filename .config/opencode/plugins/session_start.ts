#!/usr/bin/env bun
/**
 * Session start hook ported from ~/.gemini/config/hooks/session_start.py.
 *
 * Injects a compact git status and shallow fd layout once per session, when
 * the session starts inside a git repository.
 */

import { existsSync, realpathSync, statSync } from "node:fs"
import { basename, join, relative, sep } from "node:path"
import { homedir } from "node:os"
import { spawnSync } from "node:child_process"

const MAX_DIRTY_LINES = 12
const MAX_TREE_LINES = 35
const TIMEOUT_MS = 1500

function runLines(cmd: string[], cwd: string): string[] | null {
  const proc = spawnSync(cmd[0], cmd.slice(1), {
    cwd,
    encoding: "utf8",
    timeout: TIMEOUT_MS,
  })
  if (proc.error || proc.status !== 0) return null
  return proc.stdout
    .split(/\r?\n/)
    .map((line) => line.replace(/\s+$/, ""))
    .filter((line) => line.length > 0)
}

export function shouldSkipDir(cwd: string, homeDir: string = homedir()): boolean {
  if (!cwd || !existsSync(cwd)) return true
  let real: string
  try {
    if (!statSync(cwd).isDirectory()) return true
    real = realpathSync(cwd)
  } catch {
    return true
  }
  let home: string
  try {
    home = realpathSync(homeDir)
  } catch {
    return true
  }
  const skipped = [join(home, ".config", "opencode"), join(home, ".gemini")].map((dir) => {
    try {
      return realpathSync(dir)
    } catch {
      return dir
    }
  })
  if (real === home) return true
  return skipped.some((dir) => real === dir || real.startsWith(dir + sep))
}

export function buildContext(cwd: string): string | null {
  if (shouldSkipDir(cwd)) return null

  const topLines = runLines(["git", "rev-parse", "--show-toplevel"], cwd)
  if (!topLines?.length) return null
  const repoRoot = realpathSync(topLines[0])
  const realCwd = realpathSync(cwd)
  const relCwd = realCwd === repoRoot ? "." : relative(repoRoot, realCwd) || "."

  const statusLines = runLines(["git", "status", "-sb", "--untracked-files=normal"], cwd) ?? []
  const branchHdr = statusLines.length ? statusLines[0].replace(/^## /, "") : "unknown"
  const dirty = statusLines.slice(1)

  const parts = [`Repo: ${basename(repoRoot)} (cwd: ${relCwd}, branch: ${branchHdr})`]
  if (dirty.length) {
    const shown = dirty.slice(0, MAX_DIRTY_LINES)
    if (dirty.length > MAX_DIRTY_LINES) {
      shown.push(`... (+${dirty.length - MAX_DIRTY_LINES} more)`)
    }
    parts.push("Dirty:\n" + shown.join("\n"))
  }

  const tree = runLines(["fd", "--max-depth", "2", "--color=never"], cwd)
  if (tree?.length) {
    const shownTree = tree.slice(0, MAX_TREE_LINES)
    if (tree.length > MAX_TREE_LINES) {
      shownTree.push(`... (+${tree.length - MAX_TREE_LINES} more)`)
    }
    parts.push("Layout (fd -d 2):\n" + shownTree.join("\n"))
  }

  return parts.join("\n")
}

export default {
  id: "session-start",
  async setup(ctx: any) {
    const seen = new Set<string>()
    const workspace = (): string => {
      const dir = ctx?.location?.directory ?? ctx?.location?.project?.canonical ?? process.cwd()
      try {
        return realpathSync(dir)
      } catch {
        return dir
      }
    }

    await ctx.session.hook("context", (event: any) => {
      try {
        const sessionID = event?.sessionID
        if (typeof sessionID !== "string" || !sessionID || seen.has(sessionID)) return
        const msg = buildContext(workspace())
        seen.add(sessionID)
        if (!msg) return
        if (!Array.isArray(event.system)) event.system = []
        event.system.push({ type: "text", text: msg })
      } catch {
        /* fail open: session startup must not block the model call */
      }
    })
  },
}
