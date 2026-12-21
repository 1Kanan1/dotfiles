#!/usr/bin/env bun
/**
 * Shell tokenisation helpers shared by the hooks ported from ~/.gemini/config/hooks.
 */

import { homedir } from "node:os"
import { join, normalize } from "node:path"

export class Denied extends Error {}

/**
 * A POSIX-ish shlex.split. With punctuation set, runs of punctuation characters
 * are emitted as their own tokens (Python shlex punctuation_chars behaviour).
 * Returns null on an unmatched quote, like Python's ValueError.
 */
export function shlexSplit(input: string, punctuation = ""): string[] | null {
  const tokens: string[] = []
  let cur = ""
  let has = false
  let quote: "'" | '"' | null = null

  const flush = () => {
    if (has) {
      tokens.push(cur)
      cur = ""
      has = false
    }
  }

  for (let i = 0; i < input.length; i++) {
    const ch = input[i]
    if (quote === "'") {
      has = true
      if (ch === "'") quote = null
      else cur += ch
      continue
    }
    if (quote === '"') {
      has = true
      if (ch === '"') {
        quote = null
      } else if (ch === "\\" && i + 1 < input.length) {
        const nxt = input[i + 1]
        if (nxt === '"' || nxt === "\\" || nxt === "$" || nxt === "`" || nxt === "\n") {
          if (nxt !== "\n") cur += nxt
          i++
        } else {
          cur += ch
        }
      } else {
        cur += ch
      }
      continue
    }
    if (ch === "\\" && i + 1 < input.length) {
      cur += input[i + 1]
      has = true
      i++
      continue
    }
    if (ch === "'" || ch === '"') {
      quote = ch
      has = true
      continue
    }
    if (/\s/.test(ch)) {
      flush()
      continue
    }
    if (punctuation.includes(ch)) {
      flush()
      let op = ""
      while (i < input.length && punctuation.includes(input[i])) {
        op += input[i]
        i++
      }
      tokens.push(op)
      i--
      continue
    }
    cur += ch
    has = true
  }
  if (quote) return null
  flush()
  return tokens
}

/** Split on command separators; used by the .env/publish guard and snapshots. */
export function splitSegments(command: string): string[] {
  return command.split(/\s*(?:&&|\|\||;|\||\n)\s*/)
}

/** Replace quoted spans and escaped characters with spaces, keeping length. */
export function stripQuoted(command: string): string {
  const out: string[] = []
  let quote: string | null = null
  let i = 0
  while (i < command.length) {
    const ch = command[i]
    if (quote !== "'" && ch === "\\" && i + 1 < command.length) {
      out.push("  ")
      i += 2
      continue
    }
    if (quote === null && (ch === "'" || ch === '"')) {
      quote = ch
      out.push(ch)
    } else if (quote === ch) {
      quote = null
      out.push(ch)
    } else {
      out.push(quote === null ? ch : " ")
    }
    i++
  }
  return out.join("")
}

export function expandHome(p: string): string {
  if (p === "~") return homedir()
  if (p.startsWith("~/")) return join(homedir(), p.slice(2))
  return p
}

export function resolveFrom(p: string, cwd: string): string {
  const expanded = expandHome(p)
  return normalize(expanded.startsWith("/") ? expanded : join(cwd, expanded))
}

/** Quote words the way shlex.join does, for rewritten shell commands. */
export function shlexJoin(args: string[]): string {
  const safe = /^[A-Za-z0-9_@%+=:,./-]+$/
  return args
    .map((a) => (safe.test(a) ? a : `'${a.replaceAll("'", "'\\''")}'`))
    .join(" ")
}
