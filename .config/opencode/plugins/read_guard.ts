#!/usr/bin/env bun
/**
 * Read guard ported from ~/.gemini/config/hooks/read_guard.py.
 *
 * Blocks unpinned full reads of large lockfiles and generated assets. In this
 * harness a pinned read means passing `offset` (or a `limit` of 100 or less).
 */

import { readFileSync, realpathSync, statSync } from "node:fs"
import { join } from "node:path"
import { Denied } from "./lib/shell.ts"

const MIN_BYTES = 16 * 1024
const LOCK_OR_MIN_RE =
  /(?:\.lockb?|\.lockfile|\.lock\.(?:json|ya?ml|hcl|toml)|-lock\.(?:json|ya?ml|toml)|\/(?:go\.sum|Package\.resolved|npm-shrinkwrap\.json|cabal\.project\.freeze)|\.min\.[^/.]+|\.bundle\.[^/.]+|\.map|\.bak-[0-9]{8}-[0-9]{6}-[^/]+)$/i
const GENERATED_HDR_RE =
  /@generated|auto[- ]?generated|automatically generated|do not (?:edit|modify)|"lockfileVersion"|lockfile v\d/i

export type ReadVerdict = { decision: "allow" } | { decision: "deny"; reason: string }

export function evaluate(args: Record<string, unknown>, cwd: string): ReadVerdict {
  if (
    args.offset !== undefined ||
    args.StartLine !== undefined ||
    args.startLine !== undefined ||
    args.ByteOffset !== undefined
  ) {
    return { decision: "allow" }
  }
  const end = args.limit ?? args.EndLine ?? args.endLine
  if (typeof end === "number" && Number.isInteger(end) && end <= 100) {
    return { decision: "allow" }
  }

  const rawPath = args.path ?? args.filePath ?? args.TargetFile ?? args.AbsolutePath
  if (typeof rawPath !== "string" || !rawPath.trim()) return { decision: "allow" }

  const path = rawPath.startsWith("/") || !cwd ? rawPath : join(cwd, rawPath)
  let st
  try {
    st = statSync(path)
  } catch {
    return { decision: "allow" }
  }
  if (st.size <= MIN_BYTES || st.isDirectory()) return { decision: "allow" }

  const norm = "/" + path.replaceAll("\\", "/").replace(/^\/+/, "")
  let matchedKind: string | null = null
  if (LOCK_OR_MIN_RE.test(norm)) {
    matchedKind = "lockfile or generated asset"
  } else {
    try {
      const head = readFileSync(path).subarray(0, 1024).toString("utf8")
      if (GENERATED_HDR_RE.test(head)) matchedKind = "auto-generated file"
    } catch {
      return { decision: "allow" }
    }
  }
  if (matchedKind === null) return { decision: "allow" }

  const sizeKb = Math.round(st.size / 1024)
  return {
    decision: "deny",
    reason:
      `Blocked full read of large ${matchedKind} (${sizeKb} KB). ` +
      "Search with grep/rg first, then pass offset and limit if a slice is needed.",
  }
}

export default {
  id: "read-guard",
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
        if (event?.tool !== "read") return
        const args = event.input
        if (!args || typeof args !== "object") return
        const verdict = evaluate(args, workspace())
        if (verdict.decision === "deny") throw new Denied(verdict.reason)
      } catch (e) {
        if (e instanceof Denied) throw e
        /* fail open on internal errors */
      }
    })
  },
}
