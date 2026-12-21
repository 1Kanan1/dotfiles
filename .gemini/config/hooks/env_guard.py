#!/usr/bin/env python3
"""PreToolUse hook: .env guard, .git write guard, git force-push deny, and publish/deploy prompts."""

import json
import os
import re
import shlex
import sys

REDIRECT_RE = re.compile(r"(?:&>>|&>|>>|<<|<>|>\||>&|>|<)")
SEGMENT_RE = re.compile(r"\s*(?:&&|\|\||;|\||\n)\s*")
SUBSHELL_RE = re.compile(r"\$\(([^()]*)\)|`([^`]*)`")
ENV_WILDCARD_RE = re.compile(r"(?:^|/)\.env\*")

SHELLS = {"sh", "bash", "zsh", "dash", "ksh", "ash", "fish"}
WRAPPERS = {"env", "command", "exec", "nohup", "time"}
SEARCH_BINS = {"rg", "grep", "egrep", "fgrep", "ag"}

GIT_VALUE_FLAGS = {
    "-C", "-c", "--git-dir", "--work-tree",
    "--namespace", "--exec-path", "--config-env",
}

PUBLISH_SUBCOMMANDS: dict[str, set[str]] = {
    "npm": {"publish", "unpublish", "dist-tag", "owner"},
    "pnpm": {"publish", "unpublish", "deploy"},
    "bun": {"publish", "unpublish"},
    "yarn": {"publish", "unpublish"},
    "cargo": {"publish", "yank"},
    "deno": {"publish"},
    "uv": {"publish"},
    "poetry": {"publish"},
    "twine": {"upload"},
    "gcloud": {"deploy"},
    "vercel": {"deploy"},
    "netlify": {"deploy"},
    "flyctl": {"deploy"},
    "fly": {"deploy"},
    "terraform": {"apply", "destroy"},
    "pulumi": {"up", "destroy"},
    "kubectl": {"apply", "delete", "drain", "cordon"},
    "wrangler": {"deploy", "publish"},
}

PUBLISH_PAIRS: dict[str, set[str]] = {
    "gcloud app": {"deploy", "delete"},
    "gcloud functions": {"deploy", "delete"},
    "doctl apps": {"create", "delete"},
    "doctl databases": {"create", "delete"},
    "aws s3": {"sync", "rm"},
    "aws ec2": {"terminate-instances"},
    "heroku": {"run", "destroy"},
}


def is_protected_env_path(raw: str) -> bool:
    cleaned = raw.strip().strip("'\"").rstrip("/")
    name = os.path.basename(cleaned)
    if not name or name.endswith(".example"):
        return False
    return name == ".env" or name.startswith(".env.")


def is_git_internal_path(raw: str) -> bool:
    parts = os.path.normpath(raw.strip().strip("'\"")).split(os.sep)
    return ".git" in parts


def tokenize(cmd: str) -> list[str]:
    try:
        return shlex.split(cmd)
    except ValueError:
        return cmd.split()


def unwrap_nested(cmd: str) -> list[str]:
    nested: list[str] = []
    for m in SUBSHELL_RE.finditer(cmd):
        inner = m.group(1) or m.group(2)
        if inner:
            nested.append(inner)

    for seg in SEGMENT_RE.split(cmd):
        tokens = tokenize(seg)
        if not tokens:
            continue
        prog = os.path.basename(tokens[0])
        args = tokens[1:]
        if prog == "eval" and args:
            nested.append(" ".join(args))
        elif prog in SHELLS and "-c" in args:
            c_idx = args.index("-c")
            if c_idx + 1 < len(args):
                nested.append(args[c_idx + 1])

    return nested


def git_subcommand(args: list[str]) -> tuple[str, list[str]] | None:
    """Skip git global flags (-C, -c, etc.) and return (subcommand, rest)."""
    i = 0
    while i < len(args):
        if args[i] in GIT_VALUE_FLAGS:
            i += 2
            continue
        if args[i].startswith("-"):
            i += 1
            continue
        return args[i], args[i + 1 :]
    return None


def check_publish(prog: str, args: list[str]) -> str | None:
    pos_args = [a for a in args if not a.startswith("-")]
    subs = set(PUBLISH_SUBCOMMANDS.get(prog, ()))
    for idx, arg in enumerate(pos_args):
        next_arg = pos_args[idx + 1] if idx + 1 < len(pos_args) else ""
        for key in (f"{prog} {arg}", f"{prog} {arg} {next_arg}".strip()):
            subs.update(PUBLISH_PAIRS.get(key, ()))
    if not subs:
        return None
    for arg in pos_args:
        if arg in subs:
            return f"`{prog} {arg}` publishes or deploys to a remote and cannot be undone locally."
    return None


def check_shell_command(cmd: str, depth: int = 0) -> tuple[str, str] | None:
    """Return ('deny' | 'ask', reason) if guarded, else None. Deny takes priority."""
    if depth > 3:
        return None

    ask_hit: tuple[str, str] | None = None

    for inner in unwrap_nested(cmd):
        res = check_shell_command(inner, depth + 1)
        if res:
            if res[0] == "deny":
                return res
            ask_hit = ask_hit or res

    for seg in SEGMENT_RE.split(cmd):
        tokens = tokenize(seg)
        if not tokens:
            continue

        # Bare `env` or `printenv` dumps secrets from the environment.
        first = os.path.basename(tokens[0])
        if first == "printenv":
            return ("deny", "Blocked by guard: `printenv` exposes environment secrets.")

        idx = 0
        saw_env = False
        while idx < len(tokens) and (
            ("=" in tokens[idx] and not tokens[idx].startswith("-"))
            or os.path.basename(tokens[idx]) in WRAPPERS
        ):
            if os.path.basename(tokens[idx]) == "env":
                saw_env = True
            idx += 1
        if idx >= len(tokens):
            if saw_env:
                return ("deny", "Blocked by guard: bare `env` exposes environment secrets.")
            continue

        prog = os.path.basename(tokens[idx])
        args = tokens[idx + 1 :]

        if prog == "printenv":
            return ("deny", "Blocked by guard: `printenv` exposes environment secrets.")

        # 1. Search tools scanning hidden/recursive files without excluding .env*
        if prog in SEARCH_BINS:
            excludes_env = any(
                ".env*" in a and ("exclude" in a or "!" in a) for a in args
            )
            if prog in {"grep", "egrep", "fgrep"}:
                is_recursive = any(
                    a in {"-r", "-R", "--recursive"}
                    or (a.startswith("-") and not a.startswith("--") and ("r" in a or "R" in a))
                    for a in args
                )
                if is_recursive and not excludes_env:
                    return ("deny", "Blocked by guard: recursive grep without --exclude='.env*'.")
            if prog == "rg":
                if any(a in {"--hidden", "-."} for a in args) and not excludes_env:
                    return ("deny", "Blocked by guard: rg --hidden without --glob '!.env*'.")

        # 2. Direct .env / .env* token or redirect check
        for tok in tokens:
            for part in REDIRECT_RE.split(tok):
                part = part.strip()
                if not part:
                    continue
                if ENV_WILDCARD_RE.search(part) and not any(
                    ex in tok for ex in ("exclude", "!")
                ):
                    return ("deny", f"Blocked by guard: wildcard targeting .env ({part}).")
                if is_protected_env_path(part):
                    return ("deny", f"Blocked by guard: access to {part} is denied (only *.example is allowed).")

        # 3. Git force-push / remote-delete (deny) and push / reset --hard (ask)
        if prog == "git":
            parsed = git_subcommand(args)
            if parsed:
                sub, rest = parsed
                if sub == "push":
                    if any(t in {"--force", "-f"} for t in rest):
                        return ("deny", "Force push blocked. Use --force-with-lease if genuinely required.")
                    if any(t.startswith("+") for t in rest):
                        return ("deny", "Force push (+refspec) blocked. Use --force-with-lease if genuinely required.")
                    if any(t in {"--delete", "-d"} for t in rest):
                        return ("deny", "Deleting a remote branch is blocked.")
                    ask_hit = ask_hit or ("ask", "`git push` writes to a remote and cannot be undone by snapshots.")
                elif sub == "reset" and "--hard" in rest:
                    ask_hit = ask_hit or ("ask", "`git reset --hard` discards local changes.")

        # 4. Remote publish / deploy commands (ask)
        pub_reason = check_publish(prog, args)
        if pub_reason:
            ask_hit = ask_hit or ("ask", pub_reason)

    return ask_hit


def main() -> None:
    try:
        payload = json.load(sys.stdin)
    except Exception:
        print(json.dumps({"decision": "allow"}))
        return

    tool_call = payload.get("toolCall") or {}
    name = tool_call.get("name", "")
    args = tool_call.get("args") or {}

    if name in {"read_file", "write_file", "edit_file"}:
        path = (
            args.get("Path")
            or args.get("TargetFile")
            or args.get("AbsolutePath")
            or args.get("path")
            or ""
        )
        if path and is_protected_env_path(path):
            print(json.dumps({
                "decision": "deny",
                "reason": f"Blocked by guard: {path} is protected (only *.example is allowed).",
            }))
            return
        if name in {"write_file", "edit_file"} and path and is_git_internal_path(path):
            print(json.dumps({
                "decision": "deny",
                "reason": f"Blocked by guard: writing inside .git ({path}) is denied.",
            }))
            return

    if name == "run_command":
        verdict = check_shell_command(args.get("CommandLine") or "")
        if verdict:
            print(json.dumps({"decision": verdict[0], "reason": verdict[1]}))
            return

    print(json.dumps({"decision": "allow"}))


if __name__ == "__main__":
    main()
