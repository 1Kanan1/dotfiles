#!/usr/bin/env bun
/**
 * bash-guard tests: redundant cd stripping, shell reader/loop denies, and
 * find/grep rewrites to fd/rg, ported from ~/.gemini/config/hooks/bash_guard.py.
 */
import { mkdtempSync, realpathSync, rmSync } from "node:fs"
import { tmpdir } from "node:os"
import { join } from "node:path"

const { evaluate } = await import("../bash_guard.ts")
const mod = await import("../bash_guard.ts")

const cwd = realpathSync(mkdtempSync(join(tmpdir(), "bash-guard-")))
let pass = 0
let fail = 0
const t = (label: string, ok: boolean, detail = "") => {
  if (ok) pass++
  else fail++
  console.log(`  ${ok ? "ok  " : "FAIL"}  ${label}${detail ? "  -> " + detail : ""}`)
}
const deny = (cmd: string, cwdArg = cwd) => evaluate(cmd, cwdArg).decision === "deny"
const allow = (cmd: string, cwdArg = cwd) => evaluate(cmd, cwdArg).decision === "allow"

console.log("\nREDUNDANT CD")
{
  const r = evaluate(`ls && pwd`, cwd)
  t("plain command is unchanged", r.decision === "allow" && r.command === undefined)
  const cd = evaluate(`cd ${cwd} && ls`, cwd)
  t("cd to cwd is stripped", cd.decision === "allow" && cd.command === "ls", JSON.stringify(cd))
  const other = evaluate("cd /tmp && ls", cwd)
  t("cd elsewhere is kept", other.decision === "allow" && other.command === undefined)
  const semi = evaluate(`cd "${cwd}"; ls`, cwd)
  t("cd with ; is stripped", semi.decision === "allow" && semi.command === "ls")
}

console.log("\nSHELL FILE READERS")
for (const c of [
  "cat package.json",
  "cat -n package.json | head",
  "head -n 5 package.json",
  "head package.json",
  "tail -n 5 package.json",
  "sed -n '1,10p' package.json",
  "sed -n 1,10p package.json",
  "awk '{print}' package.json",
  "nl package.json",
  "bat package.json",
  "less package.json",
  "cat package.json | wc -l",
  "head -n 5 package.json | wc -l",
  "awk -F, '{print $1}' file.csv",
  "rg -n foo package.json | tail -20",
  "rg -n foo package.json | head",
  "rg -n foo package.json | sed -n '1,5p'",
  "git log | tail -20",
]) {
  t(`denies: ${c}`, deny(c))
}
{
  const r = evaluate("rg -n foo package.json | tail -20", cwd)
  t(
    "reader denial points at the read tool",
    r.decision === "deny" && r.reason.startsWith("Blocked. Use read") && r.reason.includes("Do not retry"),
    JSON.stringify(r),
  )
}
for (const c of [
  "ls -la | cat",
  "echo hi | cat",
  "sed -i '' 's/a/b/' package.json",
  "cat",
  "tail -f app.log",
  "echo hi | sed 's/hi/bye/'",
]) {
  t(`allows: ${c}`, allow(c))
}

console.log("\nLOOPS")
for (const c of [
  "for f in *; do cat $f; done",
  "while read l; do cat $l; done < list",
  "for f in *; do grep foo $f; done",
  "for f in *; do head $f; done",
]) {
  t(`denies loop: ${c}`, deny(c))
}
for (const c of [
  "for f in *; do echo $f; done",
  "for f in *; do cat $f; done > out",
  "for f in *; do echo $f; done > out",
]) {
  t(`allows loop: ${c}`, allow(c), JSON.stringify(evaluate(c, cwd)))
}

console.log("\nFIND / GREP REWRITES")
{
  const r = evaluate("find . -name '*.ts'", cwd)
  t("plain find is rewritten to fd", r.decision === "allow" && r.command?.startsWith("fd "), JSON.stringify(r))
  t("rewrite keeps name glob", r.decision === "allow" && r.command?.includes("*.ts") === true)
  const max = evaluate("find src -maxdepth 2 -type f -name '*.ts'", cwd)
  t(
    "find maxdepth/type become fd flags",
    max.decision === "allow" && max.command?.includes("-t f") === true && max.command?.includes("-d 2") === true,
    JSON.stringify(max),
  )
  const hidden = evaluate("find .config -name '*.json'", cwd)
  t(
    "find hidden path adds -H and .env exclusion",
    hidden.decision === "allow" && hidden.command?.includes("-H") === true && hidden.command?.includes("--exclude=.env*") === true,
    JSON.stringify(hidden),
  )
  const nm = evaluate("find node_modules -name '*.js'", cwd)
  t("find node_modules adds --no-ignore", nm.decision === "allow" && nm.command?.includes("-I") === true, JSON.stringify(nm))
  const r1 = evaluate("grep -rn foo src", cwd)
  t("recursive grep is rewritten to rg", r1.decision === "allow" && r1.command === "rg -n foo src", JSON.stringify(r1))
  const r2 = evaluate("grep -r foo .", cwd)
  t("recursive grep in . drops the dot", r2.decision === "allow" && r2.command === "rg foo", JSON.stringify(r2))
  const fixed = evaluate("grep -rF foo src", cwd)
  t("grep -F becomes rg -F", fixed.decision === "allow" && fixed.command?.includes("-F") === true, JSON.stringify(fixed))
  const excl = evaluate("grep -rn --include='*.ts' foo src", cwd)
  t("grep --include becomes rg type add", excl.decision === "allow" && excl.command?.includes("--type-add") === true, JSON.stringify(excl))
  const notRec = evaluate("grep -n foo package.json", cwd)
  t("non-recursive grep is untouched", notRec.decision === "allow" && notRec.command === undefined)
  const noArg = evaluate("find . -name '*.ts' -delete", cwd)
  t("find -delete is left unchanged", noArg.decision === "allow" && noArg.command === undefined)
  const xargs = evaluate("find . -type f | xargs cat", cwd)
  t("find | xargs cat is denied", xargs.decision === "deny")
  const xargsGrep = evaluate("find . -type f | xargs grep foo", cwd)
  t("find | xargs grep is denied", xargsGrep.decision === "deny")
  const execGrep = evaluate("find . -name '*.ts' -exec grep foo {} +", cwd)
  t("find -exec grep is denied", execGrep.decision === "deny")
  const envTarget = evaluate("grep -r foo .env", cwd)
  t("grep .env is left for env-guard", envTarget.decision === "allow" && envTarget.command === undefined)
}

console.log("\nHOOK WIRING")
{
  let before: ((e: any) => Promise<void>) | null = null
  const ctx: any = {
    location: { directory: cwd, project: { canonical: cwd } },
    tool: {
      hook: async (name: string, fn: any) => {
        if (name === "execute.before") before = fn
      },
    },
  }
  await mod.default.setup(ctx)
  t("execute.before registered", before !== null)
  const e: any = { tool: "shell", input: { command: "cat package.json" } }
  let denied = false
  try {
    await before!(e)
  } catch {
    denied = true
  }
  t("hook denies shell cat", denied)
  const rewrite: any = { tool: "shell", input: { command: "find . -name '*.ts'" } }
  await before!(rewrite)
  t("hook rewrites event.input.command", rewrite.input.command.startsWith("fd "), rewrite.input.command)
  const nonShell: any = { tool: "read", input: { path: "README.md" } }
  await before!(nonShell)
  t("hook ignores non-shell tools", true)
}

console.log(`\n${pass} passed, ${fail} failed`)
rmSync(cwd, { recursive: true, force: true })
process.exit(fail ? 1 : 0)
