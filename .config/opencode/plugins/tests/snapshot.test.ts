#!/usr/bin/env bun
/**
 * Snapshot engine tests: destructive commands and file edits get a restore
 * point under OPENCODE_BACKUP_ROOT, with manifests, caps, and pruning.
 */
import {
  mkdirSync,
  mkdtempSync,
  readFileSync,
  readdirSync,
  realpathSync,
  rmSync,
  symlinkSync,
  truncateSync,
  utimesSync,
  writeFileSync,
} from "node:fs"
import { spawnSync } from "node:child_process"
import { homedir, tmpdir } from "node:os"
import { join, normalize } from "node:path"

const STORE = mkdtempSync(join(tmpdir(), "opencode-store-"))
process.env.OPENCODE_BACKUP_ROOT = STORE

const mod = await import("../snapshot.ts")
const { backupRoot, backupTargets, collectTargets } = mod

const root = mkdtempSync(join(tmpdir(), "opencode-snap-"))
const repo = join(root, "repo")
mkdirSync(repo)
const sh = (c: string, cwd = repo) => spawnSync(c, { cwd, shell: "/bin/zsh", encoding: "utf8" })
sh("git init -q .")
sh("git config user.email t@t.t && git config user.name t")
writeFileSync(join(repo, "tidy.txt"), "committed\n")
sh("git add -A && git commit -qm init")
writeFileSync(join(repo, "dirty-tracked.txt"), "modified\n")
writeFileSync(join(repo, "untracked.txt"), "new\n")

let pass = 0
let fail = 0
const t = (label: string, ok: boolean, detail = "") => {
  if (ok) pass++
  else fail++
  console.log(`  ${ok ? "ok  " : "FAIL"}  ${label}${detail ? "  -> " + detail : ""}`)
}
const backupDirs = () => readdirSync(STORE).filter((n) => n !== "errors.log" && n !== ".last_prune").sort()
const countManifests = () =>
  readdirSync(STORE, { recursive: true }).filter((n) => String(n).endsWith("manifest.json")).length

console.log("\nBACKUP ROOT")
{
  t("honours OPENCODE_BACKUP_ROOT", backupRoot() === normalize(STORE), backupRoot())
  delete process.env.OPENCODE_BACKUP_ROOT
  t(
    "defaults to ~/.cache/opencode-backups",
    backupRoot() === normalize(join(homedir(), ".cache", "opencode-backups")),
    backupRoot(),
  )
  process.env.OPENCODE_BACKUP_ROOT = STORE
}

console.log("\nTARGET COLLECTION")
{
  const a = join(repo, "a.txt")
  const b = join(repo, "b.txt")
  writeFileSync(a, "a\n")
  writeFileSync(b, "b\n")
  const rm = collectTargets("rm a.txt b.txt", repo)
  t("rm records both operands", rm.targets.includes(a) && rm.targets.includes(b))
  t("label records rm", rm.label.includes("rm"), rm.label)
}
{
  const clob = join(repo, "clobber.txt")
  writeFileSync(clob, "old\n")
  const r = collectTargets("echo new > clobber.txt", repo)
  t("redirect to existing file is a target", r.targets.includes(clob), JSON.stringify(r))
  writeFileSync(join(repo, "my file.txt"), "x\n")
  const q = collectTargets(`rm "my file.txt"`, repo)
  t("quoted path with spaces is a target", q.targets.includes(join(repo, "my file.txt")))
  const cd = collectTargets("cd . && rm a.txt", repo)
  t("cd updates working dir", cd.targets.includes(join(repo, "a.txt")))
}
{
  writeFileSync(join(repo, "giant.txt"), "")
  truncateSync(join(repo, "giant.txt"), 50 * 1024 * 1024 + 1)
  const r = collectTargets("rm giant.txt", repo)
  t("large file target still collected", r.targets.includes(join(repo, "giant.txt")))
}
{
  const realRepo = realpathSync(repo)
  const r = collectTargets("git reset --hard", repo)
  t(
    "git reset --hard records dirty files",
    r.targets.includes(join(realRepo, "dirty-tracked.txt")),
    JSON.stringify(r),
  )
  t("label records git-reset", r.label.includes("git-reset"), r.label)
  writeFileSync(join(repo, "throwaway.txt"), "tmp\n")
  const clean = collectTargets("git clean -fd", repo)
  t(
    "git clean -fd records untracked file",
    clean.targets.includes(join(realRepo, "throwaway.txt")),
    JSON.stringify(clean),
  )
  const status = collectTargets("git status", repo)
  t("git status has no targets", status.targets.length === 0)
}
{
  const r = collectTargets("find . -delete", repo)
  t("find -delete records root", r.targets.includes(repo) && r.label.includes("find-delete"))
  const envPrefix = collectTargets("FOO=1 rm a.txt", repo)
  t("env assignment prefix is skipped", envPrefix.targets.includes(join(repo, "a.txt")))
}

console.log("\nBACKUP TARGETS")
{
  const a = join(repo, "a.txt")
  const dest = backupTargets([a], repo, "rm", { tool: "shell" })
  t("backup returns a directory", !!dest, String(dest))
  t("backup lives under STORE", !!dest && dest.startsWith(STORE))
  const manifest = JSON.parse(readFileSync(join(dest!, "manifest.json"), "utf8"))
  t("manifest fields", manifest.label === "rm" && manifest.cwd === repo && manifest.tool === "shell" && manifest.complete === true)
  t("manifest copied_count is 1", manifest.copied_count === 1, String(manifest.copied_count))
  t("file contents preserved", readFileSync(join(dest!, "files", "a.txt"), "utf8") === "a\n")
}
{
  t("missing target returns null", backupTargets([join(repo, "missing.txt")], repo, "rm") === null)
  const inside = join(STORE, "inside.txt")
  writeFileSync(inside, "x\n")
  t("target inside backup root returns null", backupTargets([inside], repo, "rm") === null)
  rmSync(inside)
}
{
  const d1 = backupTargets([join(repo, "tidy.txt")], repo, "dup", { tool: "shell" })
  const d2 = backupTargets([join(repo, "tidy.txt")], repo, "dup", { tool: "shell" })
  t("same-second backups do not overwrite", !!d1 && !!d2 && d1 !== d2, `${d1} ${d2}`)
}
{
  const giant = join(repo, "giant.txt")
  const dest = backupTargets([giant], repo, "rm", { tool: "shell" })
  const manifest = JSON.parse(readFileSync(join(dest!, "manifest.json"), "utf8"))
  t("over-50MB file is skipped", manifest.skipped.some((s: any) => s.reason === "size_limit") && manifest.copied_count === 0)
}
{
  const dir = join(repo, "tree")
  mkdirSync(join(dir, "nested"), { recursive: true })
  writeFileSync(join(dir, "one.txt"), "1\n")
  writeFileSync(join(dir, "nested", "two.txt"), "2\n")
  const dest = backupTargets([dir], repo, "rm", { tool: "shell" })
  const manifest = JSON.parse(readFileSync(join(dest!, "manifest.json"), "utf8"))
  t(
    "directory backup copies nested files",
    manifest.copied_count >= 2 && manifest.complete === true && manifest.skipped.length === 0,
    JSON.stringify(manifest),
  )
  t("nested file restored in backup", readFileSync(join(dest!, "files", "tree", "nested", "two.txt"), "utf8") === "2\n")
}
{
  const target = join(repo, "link.txt")
  symlinkSync(join(repo, "a.txt"), target)
  const dest = backupTargets([target], repo, "rm", { tool: "shell" })
  t("symlink backup succeeds", !!dest && readFileSync(join(dest!, "files", "link.txt"), "utf8") === "a\n")
}

console.log("\nPRUNE")
{
  const oldDir = join(STORE, "20200101-old")
  mkdirSync(oldDir, { recursive: true })
  const old = new Date(Date.now() - 15 * 86400 * 1000)
  utimesSync(oldDir, old, old)
  const marker = join(STORE, ".last_prune")
  const stale = new Date(Date.now() - 2 * 3600 * 1000)
  utimesSync(marker, stale, stale)
  backupTargets([join(repo, "tidy.txt")], repo, "rm", { tool: "shell" })
  t("backups older than 14 days are pruned", !readdirSync(STORE).includes("20200101-old"))
}

console.log("\nHOOK WIRING")
{
  let before: ((e: any) => Promise<void>) | null = null
  const ctx: any = {
    location: { directory: repo, project: { canonical: repo } },
    tool: {
      hook: async (name: string, fn: any) => {
        if (name === "execute.before") before = fn
      },
    },
  }
  await mod.default.setup(ctx)
  t("execute.before registered", before !== null)
  const countBefore = countManifests()
  writeFileSync(join(repo, "editme.txt"), "v1\n")
  await before!({ tool: "edit", input: { path: join(repo, "editme.txt") } })
  t("edit tool triggers backup", countManifests() === countBefore + 1)
  const c2 = countManifests()
  await before!({ tool: "shell", input: { command: "rm a.txt", workdir: repo } })
  t("shell rm triggers backup", countManifests() === c2 + 1)
  const c3 = countManifests()
  await before!({ tool: "shell", input: { command: "ls", workdir: repo } })
  t("read-only shell does not backup", countManifests() === c3)
}

console.log(`\n${pass} passed, ${fail} failed`)
rmSync(root, { recursive: true, force: true })
rmSync(STORE, { recursive: true, force: true })
process.exit(fail ? 1 : 0)
