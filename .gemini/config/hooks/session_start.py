#!/usr/bin/env python3
"""SessionStart hook: injects a compact git status and shallow fd layout inside git repositories."""

from __future__ import annotations

import json
import os
import subprocess
import sys

_MAX_DIRTY_LINES = 12
_MAX_TREE_LINES = 35
_TIMEOUT_SEC = 1.5


def _run_lines(cmd: list[str], cwd: str) -> list[str] | None:
    try:
        proc = subprocess.run(
            cmd,
            cwd=cwd,
            capture_output=True,
            text=True,
            timeout=_TIMEOUT_SEC,
            check=False,
        )
    except (OSError, subprocess.SubprocessError):
        return None
    if proc.returncode != 0:
        return None
    return [line.rstrip() for line in proc.stdout.splitlines() if line.strip()]


def _should_skip_dir(cwd: str) -> bool:
    if not cwd or not os.path.isdir(cwd):
        return True
    real = os.path.realpath(cwd)
    home = os.path.realpath(os.path.expanduser("~"))
    gemini_dir = os.path.join(home, ".gemini")
    return real == home or real == gemini_dir or real.startswith(gemini_dir + os.sep)


def build_context(cwd: str) -> str | None:
    if _should_skip_dir(cwd):
        return None

    top_lines = _run_lines(["git", "rev-parse", "--show-toplevel"], cwd)
    if not top_lines:
        return None
    repo_root = os.path.realpath(top_lines[0])
    real_cwd = os.path.realpath(cwd)
    rel_cwd = "." if real_cwd == repo_root else os.path.relpath(real_cwd, repo_root)

    status_lines = _run_lines(["git", "status", "-sb", "--untracked-files=normal"], cwd) or []
    branch_hdr = status_lines[0].removeprefix("## ") if status_lines else "unknown"
    dirty = status_lines[1:]

    parts = [f"Repo: {os.path.basename(repo_root)} (cwd: {rel_cwd}, branch: {branch_hdr})"]
    if dirty:
        shown = dirty[:_MAX_DIRTY_LINES]
        if len(dirty) > _MAX_DIRTY_LINES:
            shown.append(f"... (+{len(dirty) - _MAX_DIRTY_LINES} more)")
        parts.append("Dirty:\n" + "\n".join(shown))

    tree = _run_lines(["fd", "--max-depth", "2", "--color=never"], cwd)
    if tree:
        shown_tree = tree[:_MAX_TREE_LINES]
        if len(tree) > _MAX_TREE_LINES:
            shown_tree.append(f"... (+{len(tree) - _MAX_TREE_LINES} more)")
        parts.append("Layout (fd -d 2):\n" + "\n".join(shown_tree))

    return "\n".join(parts)


def evaluate(payload: dict[str, object]) -> dict[str, object]:
    raw_cwd = str(payload.get("cwd") or "")
    if not raw_cwd:
        workspaces = payload.get("workspacePaths")
        if isinstance(workspaces, list) and workspaces:
            raw_cwd = str(workspaces[0] or "")
    msg = build_context(raw_cwd)
    if not msg:
        return {}
    return {"injectSteps": [{"systemMessage": {"systemMessage": msg}}]}


def main() -> None:
    try:
        payload = json.load(sys.stdin)
    except (json.JSONDecodeError, OSError):
        sys.stdout.write("{}\n")
        return
    if not isinstance(payload, dict):
        sys.stdout.write("{}\n")
        return
    sys.stdout.write(json.dumps(evaluate(payload)) + "\n")


if __name__ == "__main__":
    main()
