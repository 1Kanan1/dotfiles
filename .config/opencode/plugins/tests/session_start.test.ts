#!/usr/bin/env bun
/**
 * session-start tests: git status/layout injection happens once per session,
 * and home / config directories are skipped.
 */
import { mkdirSync, mkdtempSync, rmSync, symlinkSync, writeFileSync } from "node:fs"
import { homedir, tmpdir } from "node:os"
import { join } from "node:path"
import { spawnSync } from "node:child_process"

const mod = await import("../session_start.ts")
const { buildContext, shouldSkipDir } = mod

const root = mkdtempSync(join(tmpdir(), "session-start-"))
const repo = join(root, "repo")
mkdirSync(repo)
const sh = (c: string, cwd = repo) => spawnSync(c, { cwd, shell: "/bin/zsh", encoding: "utf8" })
sh("git init -q .")
sh("git config user.email t@t.t && git config user.name t")
writeFileSync(join(repo, "tracked.txt"), "one\n")
sh("git add -A && git commit -qm init")
writeFileSync(join(repo, "tracked.txt"), "two\n")
writeFileSync(join(repo, "untracked.txt"), "new\n")

let pass = 0
let fail = 0
const t = (label: string, ok: boolean, detail = "") => {
  if (ok) pass++
  else fail++
  console.log(`  ${ok ? "ok  " : "FAIL"}  ${label}${detail ? "  -> " + detail : ""}`)
}

console.log("\nBUILD CONTEXT")
{
  const msg = buildContext(repo)
  t("context is built", msg !== null)
  t("names repo and branch", !!msg && msg.startsWith("Repo: repo (cwd: ., branch: main"), msg ?? "")
  t("lists dirty files", !!msg && msg.includes("Dirty:") && msg.includes("untracked.txt"), msg ?? "")
  t("includes fd layout", !!msg && msg.includes("Layout (fd -d 2):") && msg.includes("tracked.txt"))
}
{
  const sub = join(repo, "sub")
  mkdirSync(sub)
  const msg = buildContext(sub)
  t("subdirectory shows relative cwd", !!msg && msg.includes("cwd: sub"), msg ?? "")
}
{
  t("non-git directory returns null", buildContext(root) === null)
  t("missing directory returns null", buildContext(join(root, "nope")) === null)
  t("home is skipped", shouldSkipDir(homedir()))
  t("nonexistent dir is skipped", shouldSkipDir(join(root, "nope")))
}
{
  const fakeHome = join(root, "fake-home")
  const linkedOpencode = join(root, "dotfiles-opencode")
  mkdirSync(join(fakeHome, ".config"), { recursive: true })
  mkdirSync(join(fakeHome, ".gemini"))
  mkdirSync(join(fakeHome, "project"))
  mkdirSync(linkedOpencode)
  symlinkSync(linkedOpencode, join(fakeHome, ".config", "opencode"))
  t("symlinked opencode config dir is skipped", shouldSkipDir(linkedOpencode, fakeHome))
  t("gemini config dir is skipped", shouldSkipDir(join(fakeHome, ".gemini"), fakeHome))
  t("ordinary project dir is not skipped", !shouldSkipDir(join(fakeHome, "project"), fakeHome))
}

console.log("\nHOOK WIRING")
{
  let hookFn: ((e: any) => Promise<void> | void) | null = null
  const ctx: any = {
    location: { directory: repo, project: { canonical: repo } },
    session: {
      hook: async (name: string, fn: any) => {
        if (name === "context") hookFn = fn
      },
    },
  }
  await mod.default.setup(ctx)
  t("session context hook registered", hookFn !== null)
  const e1: any = { sessionID: "s1", system: [] }
  await hookFn!(e1)
  t("injects system message", e1.system.length === 1 && String(e1.system[0].text).includes("Repo: repo"))
  const e2: any = { sessionID: "s1", system: [] }
  await hookFn!(e2)
  t("does not inject twice in one session", e2.system.length === 0)
  const e3: any = { sessionID: "s2", system: [] }
  await hookFn!(e3)
  t("injects once for another session", e3.system.length === 1)
}

console.log(`\n${pass} passed, ${fail} failed`)
rmSync(root, { recursive: true, force: true })
process.exit(fail ? 1 : 0)
