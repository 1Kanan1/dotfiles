#!/usr/bin/env python3
"""PreToolUse hook: .env force_ask guard, .git write guard, git force-push deny, and publish/deploy prompts."""

from __future__ import annotations

import json
import os
import re
import shlex
import sys

REDIRECT_RE = re.compile(r"(?:&>>|&>|>>|<<|<>|>\||>&|>|<)")
SUBSHELL_RE = re.compile(r"\$\(([^()]*)\)|`([^`]*)`")
ENV_WILDCARD_RE = re.compile(r"(?:^|/)\.env\*")
ENV_ASSIGN_RE = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*=.*$")

SHELLS = {"sh", "bash", "zsh", "dash", "ksh", "ash", "fish"}
WRAPPERS = {"env", "command", "exec", "nohup", "time", "nice"}
EXCLUDE_FLAGS = {"--exclude", "-E", "--glob-not", "-G"}
STAGE_SEPS = {"&&", "||", ";", "|", "(", ")", "\n"}
ALLOWED_ENV_SUFFIXES = (".example", ".sample", ".template")
PRIORITY = {"allow": 0, "ask": 1, "force_ask": 2, "deny": 3}

GIT_VALUE_FLAGS = {"-C", "-c", "--git-dir", "--work-tree", "--namespace", "--exec-path", "--config-env"}
PUBLISH_SUBCOMMANDS: dict[str, set[str]] = {
    "npm": {"publish", "unpublish", "dist-tag", "owner"},
    "pnpm": {"publish", "unpublish", "deploy"},
    "bun": {"publish", "unpublish"},
    "cargo": {"publish", "yank"},
    "deno": {"publish"},
    "uv": {"publish"},
    "kubectl": {"apply", "delete", "drain", "cordon"},
    "terraform": {"apply", "destroy"},
}


def pick_higher(a: tuple[str, str] | None, b: tuple[str, str] | None) -> tuple[str, str] | None:
    if a is None or b is None:
        return a or b
    return a if PRIORITY[a[0]] >= PRIORITY[b[0]] else b


def is_protected_env_path(raw: str) -> bool:
    name = os.path.basename(raw.strip().strip("'\"").rstrip("/"))
    return bool(name) and not name.endswith(ALLOWED_ENV_SUFFIXES) and (name == ".env" or name.startswith(".env."))


def is_git_internal_path(raw: str) -> bool:
    return ".git" in os.path.normpath(raw.strip().strip("'\"")).split(os.sep)


def split_stages(cmd: str) -> list[list[str]]:
    lexer = shlex.shlex(cmd, posix=True, punctuation_chars=";&|()\n")
    lexer.whitespace = " \t\r"
    lexer.whitespace_split = True
    try:
        tokens = list(lexer)
    except ValueError:
        return [cmd.split()]
    stages: list[list[str]] = []
    cur: list[str] = []
    for tok in tokens:
        if tok in STAGE_SEPS:
            if cur:
                stages.append(cur)
                cur = []
        else:
            cur.append(tok)
    if cur:
        stages.append(cur)
    return stages


def unwrap_stage(tokens: list[str]) -> tuple[str, list[str], bool]:
    """Return (prog_basename, args, saw_env)."""
    i, saw_env = 0, False
    while i < len(tokens):
        if ENV_ASSIGN_RE.match(tokens[i]):
            i += 1
            continue
        base = os.path.basename(tokens[i])
        if base not in WRAPPERS:
            return base, tokens[i + 1 :], saw_env
        saw_env |= base == "env"
        i += 1
        while i < len(tokens):
            arg = tokens[i]
            if arg == "--":
                i += 1
                break
            if (base == "env" and arg in {"-u", "-C", "-S"}) or (base == "nice" and arg == "-n"):
                i += 2
            elif arg.startswith("-") or (base == "env" and ENV_ASSIGN_RE.match(arg)):
                i += 1
            else:
                break
    return "", [], saw_env


def git_subcommand(args: list[str]) -> tuple[str, list[str]] | None:
    i = 0
    while i < len(args):
        if args[i] in GIT_VALUE_FLAGS:
            i += 2
        elif args[i].startswith("-"):
            i += 1
        else:
            return args[i], args[i + 1 :]
    return None


def check_shell_command(cmd: str, depth: int = 0) -> tuple[str, str] | None:
    """Return ('deny' | 'force_ask' | 'ask', reason) if guarded, else None."""
    if depth > 3:
        return None

    verdict: tuple[str, str] | None = None
    stages = split_stages(cmd)

    # Recurse into subshells, eval, and `sh -c ...`.
    nested = [m.group(1) or m.group(2) for m in SUBSHELL_RE.finditer(cmd) if m.group(1) or m.group(2)]
    for tokens in stages:
        prog, args, _ = unwrap_stage(tokens)
        if prog == "eval" and args:
            nested.append(" ".join(args))
        elif prog in SHELLS and "-c" in args and (idx := args.index("-c")) + 1 < len(args):
            nested.append(args[idx + 1])

    for inner in nested:
        verdict = pick_higher(verdict, check_shell_command(inner, depth + 1))
        if verdict and verdict[0] == "deny":
            return verdict

    for tokens in stages:
        prog, args, saw_env = unwrap_stage(tokens)
        if not prog:
            if saw_env:
                verdict = pick_higher(verdict, ("force_ask", "Bare `env` exposes environment secrets."))
            continue
        if prog == "printenv":
            verdict = pick_higher(verdict, ("force_ask", "`printenv` exposes environment secrets."))

        for idx, tok in enumerate(tokens):
            if idx > 0 and tokens[idx - 1] in EXCLUDE_FLAGS:
                continue
            for part in (p.strip() for p in REDIRECT_RE.split(tok) if p.strip()):
                if ENV_WILDCARD_RE.search(part) and not any(ex in tok for ex in ("exclude", "!")):
                    verdict = pick_higher(verdict, ("force_ask", f"Wildcard targets .env files ({part})."))
                elif is_protected_env_path(part):
                    verdict = pick_higher(verdict, ("force_ask", f"Access to {part} requires approval (templates are auto-allowed)."))

        if prog == "git" and (parsed := git_subcommand(args)):
            sub, rest = parsed
            if sub == "push":
                if any(t in {"--force", "-f"} or t.startswith("+") for t in rest):
                    return ("deny", "Force push blocked. Use --force-with-lease if genuinely required.")
                if any(t in {"--delete", "-d"} for t in rest):
                    return ("deny", "Deleting a remote branch is blocked.")
                verdict = pick_higher(verdict, ("ask", "`git push` writes to a remote and cannot be undone by snapshots."))
            elif sub == "reset" and "--hard" in rest:
                verdict = pick_higher(verdict, ("ask", "`git reset --hard` discards local changes."))

        if subs := PUBLISH_SUBCOMMANDS.get(prog):
            for arg in (a for a in args if not a.startswith("-")):
                if arg in subs:
                    verdict = pick_higher(verdict, ("ask", f"`{prog} {arg}` publishes or deploys to a remote and cannot be undone locally."))
                    break

    return verdict


def evaluate_tool_call(tool_call: dict[str, object]) -> dict[str, object]:
    name = str(tool_call.get("name") or "")
    args = tool_call.get("args")
    if not isinstance(args, dict):
        return {"decision": "allow"}

    if name in {"read_file", "write_file", "edit_file"}:
        path = next((v for k in ("Path", "TargetFile", "AbsolutePath", "path") if isinstance(v := args.get(k), str) and v), "")
        if path and name in {"write_file", "edit_file"} and is_git_internal_path(path):
            return {"decision": "deny", "reason": f"Blocked by guard: writing inside .git ({path}) is denied."}
        if path and is_protected_env_path(path):
            return {"decision": "force_ask", "reason": f"{path} is a protected env file (templates are auto-allowed)."}

    if name == "run_command" and isinstance(cmd := args.get("CommandLine"), str) and cmd.strip():
        if verdict := check_shell_command(cmd):
            return {"decision": verdict[0], "reason": verdict[1]}

    return {"decision": "allow"}


def main() -> None:
    try:
        payload = json.load(sys.stdin)
    except Exception:
        print('{"decision": "allow"}')
        return
    tool_call = payload.get("toolCall")
    print(json.dumps(evaluate_tool_call(tool_call) if isinstance(tool_call, dict) else {"decision": "allow"}))


if __name__ == "__main__":
    main()
