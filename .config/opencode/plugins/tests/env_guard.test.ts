#!/usr/bin/env bun
/**
 * env-guard tests: .env and .git protection, secret dumps, recursive hidden
 * searches, push/reset/publish checks, and OpenCode permission/tool hook wiring.
 */
const mod = await import("../env_guard.ts")
const {
  checkShellCommand,
  isProtectedEnvPath,
  isGitInternalPath,
  toolPaths,
} = mod

let pass = 0
let fail = 0
const t = (label: string, ok: boolean, detail = "") => {
  if (ok) pass++
  else fail++
  console.log(`  ${ok ? "ok  " : "FAIL"}  ${label}${detail ? "  -> " + detail : ""}`)
}
const verdict = (cmd: string) => checkShellCommand(cmd)
const deny = (cmd: string) => verdict(cmd)?.decision === "deny"
const ask = (cmd: string) => verdict(cmd)?.decision === "ask"
const none = (cmd: string) => verdict(cmd) === null

console.log("\nPATHS AND PATCHES")
for (const [p, want] of [
  [".env", true],
  ["/repo/.env", true],
  ["/repo/.env.local", true],
  ["'./.env.production'", true],
  [".env.example", false],
  ["/repo/.env.local.example", false],
  ["/repo/.envrc", false],
  ["/repo/env", false],
] as const) {
  t(`isProtectedEnvPath(${p})`, isProtectedEnvPath(p) === want)
}
for (const [p, want] of [
  [".git", true],
  [".git/config", true],
  ["/repo/.git/hooks/pre-commit", true],
  [".github/workflows/x.yml", false],
  ["repo/git/config", false],
] as const) {
  t(`isGitInternalPath(${p})`, isGitInternalPath(p) === want)
}
t("toolPaths read", toolPaths("read", { path: ".env" })[0] === ".env")
t("toolPaths patch extracts files", toolPaths("patch", { patchText: "*** Begin Patch\n*** Update File: src/a.ts\n@@\n*** Add File: .env\n+x\n*** End Patch" }).includes(".env"))

console.log("\nENV DUMPS AND SEARCHES")
for (const c of [
  "printenv",
  "printenv PATH",
  "env",
  "env FOO=bar",
  "rg --hidden foo",
  "rg -. foo",
  "grep -r foo .",
  "egrep -R foo .",
  "fgrep -r foo .",
  "cat .env",
  "cat .env.local",
  "echo x > .env",
  "cat .env*",
  "echo hi > .env.*",
]) {
  t(`denies: ${c}`, deny(c), JSON.stringify(verdict(c)))
}
for (const c of [
  "cat .env.example",
  "rg foo",
  "rg --hidden -g '!.env*' foo",
  "rg --hidden --glob '!.env*' foo",
  "grep -r --exclude='.env*' foo .",
  "grep -n foo .env.example",
  "env FOO=bar bun test",
  "printf '%s\\n' .env.example",
  "echo .env.example",
]) {
  t(`allows: ${c}`, none(c), JSON.stringify(verdict(c)))
}

console.log("\nGIT PUSH / RESET / PUBLISH")
for (const c of [
  "git push --force origin main",
  "git push -f",
  "git -c k=v push --force",
  "git -C /elsewhere push --force",
  "git --no-pager push --force origin main",
  "git push origin +main",
  "git push --delete origin main",
  "git push -d origin main",
]) {
  t(`denies: ${c}`, deny(c), JSON.stringify(verdict(c)))
}
for (const c of [
  "git push",
  "git push origin main",
  "git push --force-with-lease origin main",
  "git push --follow-tags origin main",
  "git -C /elsewhere push",
  "git -c k=v push origin main",
  "git reset --hard",
  "git -C /elsewhere reset --hard HEAD~1",
  "npm publish",
  "pnpm deploy",
  "cargo publish",
  "vercel deploy",
  "kubectl apply -f k8s/deploy.yaml",
  "terraform apply",
  "aws s3 sync a s3://b",
  "gcloud functions deploy x",
  "heroku run bash",
  "doctl apps create",
]) {
  t(`asks: ${c}`, ask(c), JSON.stringify(verdict(c)))
}
for (const c of [
  "git commit -m \"push --force\"",
  "git status",
  "npm test",
  "bun run test",
  "echo deploy",
]) {
  t(`allows: ${c}`, none(c), JSON.stringify(verdict(c)))
}

console.log("\nNESTED COMMANDS")
{
  t("sh -c cat .env is denied", deny(`sh -c 'cat .env'`))
  t("bash -c git push asks", ask(`bash -c 'git push'`))
  t("eval printenv is denied", deny(`eval 'printenv'`))
  t("backtick printenv is denied", deny("echo `printenv`"))
  t("$() cmd is denied", deny("echo $(env)"))
}

console.log("\nOPENCODE HOOK WIRING")
{
  let permHook: ((e: any) => Promise<void>) | null = null
  let before: ((e: any) => Promise<void>) | null = null
  const ctx: any = {
    location: { directory: process.cwd(), project: { canonical: process.cwd() } },
    permission: {
      hook: async (name: string, fn: any) => {
        if (name === "evaluate") permHook = fn
      },
    },
    tool: {
      hook: async (name: string, fn: any) => {
        if (name === "execute.before") before = fn
      },
    },
  }
  await mod.default.setup(ctx)
  t("permission hook registered", permHook !== null)
  t("execute.before registered", before !== null)

  const evalCmd = async (command: string, effect: "allow" | "ask" = "allow") => {
    const ev: any = { sessionID: "s", action: "shell", resources: [command], effect }
    await permHook!(ev)
    return ev
  }
  {
    const ev = await evalCmd("cat .env")
    t("permission denies .env shell access", ev.effect === "deny")
  }
  {
    const ev = await evalCmd("git push")
    t("permission asks for git push", ev.effect === "ask" && typeof ev.message === "string")
  }
  {
    const ev = await evalCmd("git push", "ask")
    t("existing ask is preserved", ev.effect === "ask")
  }
  {
    const ev = await evalCmd("bun run test")
    t("safe command stays allow", ev.effect === "allow")
  }
  {
    const ev: any = { sessionID: "s", action: "read", resources: [".env"], effect: "allow" }
    await permHook!(ev)
    t("non-shell permission is ignored", ev.effect === "allow")
  }
  {
    let denied = false
    try {
      await before!({ tool: "read", input: { path: ".env" } })
    } catch {
      denied = true
    }
    t("read tool .env denied", denied)
  }
  {
    let denied = false
    try {
      await before!({ tool: "write", input: { path: ".git/config" } })
    } catch {
      denied = true
    }
    t("write tool .git denied", denied)
  }
  {
    let denied = true
    try {
      await before!({ tool: "read", input: { path: ".env.example" } })
      denied = false
    } catch {
      /* ignore */
    }
    t("read tool .env.example allowed", !denied)
  }
  {
    let denied = false
    try {
      await before!({ tool: "patch", input: { patchText: "*** Begin Patch\n*** Add File: .env\n+x\n*** End Patch" } })
    } catch {
      denied = true
    }
    t("patch tool .env denied", denied)
  }
}

console.log(`\n${pass} passed, ${fail} failed`)
process.exit(fail ? 1 : 0)
