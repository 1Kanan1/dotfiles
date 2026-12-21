#!/usr/bin/env python3
"""PreToolUse hook for read_file: blocks unpinned full reads of large lockfiles and generated files."""

from __future__ import annotations

import json
import os
import re
import sys

_MIN_BYTES = 16 * 1024
_LOCK_OR_MIN_RE = re.compile(
    r"(?:"
    r"\.lockb?"
    r"|\.lockfile"
    r"|\.lock\.(?:json|ya?ml|hcl|toml)"
    r"|-lock\.(?:json|ya?ml|toml)"
    r"|/(?:go\.sum|Package\.resolved|npm-shrinkwrap\.json|cabal\.project\.freeze)"
    r"|\.min\.[^/.]+"
    r"|\.bundle\.[^/.]+"
    r"|\.map"
    r"|\.bak-[0-9]{8}-[0-9]{6}-[^/]+"
    r")$",
    re.IGNORECASE,
)
_GENERATED_HDR_RE = re.compile(
    rb"@generated|auto[- ]?generated|automatically generated|do not (?:edit|modify)|\"lockfileVersion\"|lockfile v\d",
    re.IGNORECASE,
)


def evaluate(args: dict[str, object], cwd: str) -> dict[str, object]:
    if args.get("StartLine") is not None or args.get("startLine") is not None or args.get("ByteOffset") is not None:
        return {"decision": "allow"}
    end_line = args.get("EndLine")
    if isinstance(end_line, int) and not isinstance(end_line, bool) and end_line <= 100:
        return {"decision": "allow"}

    raw_path = (
        args.get("Path")
        or args.get("TargetFile")
        or args.get("AbsolutePath")
        or args.get("path")
        or ""
    )
    if not isinstance(raw_path, str) or not raw_path.strip():
        return {"decision": "allow"}

    path = raw_path if os.path.isabs(raw_path) or not cwd else os.path.join(cwd, raw_path)
    try:
        st = os.stat(path)
    except OSError:
        return {"decision": "allow"}

    if st.st_size <= _MIN_BYTES or os.path.isdir(path):
        return {"decision": "allow"}

    norm = "/" + path.replace("\\", "/").lstrip("/")
    matched_kind: str | None = None
    if _LOCK_OR_MIN_RE.search(norm):
        matched_kind = "lockfile or generated asset"
    else:
        try:
            with open(path, "rb") as fh:
                head = fh.read(1024)
        except OSError:
            return {"decision": "allow"}
        if _GENERATED_HDR_RE.search(head):
            matched_kind = "auto-generated file"

    if matched_kind is None:
        return {"decision": "allow"}

    size_kb = round(st.st_size / 1024)
    return {
        "decision": "deny",
        "reason": (
            f"Blocked full read of large {matched_kind} ({size_kb} KB). "
            "Search with rg first, then pass StartLine and EndLine if a slice is needed."
        ),
    }


def main() -> None:
    try:
        payload = json.load(sys.stdin)
    except (json.JSONDecodeError, OSError):
        sys.stdout.write("{}\n")
        return

    tool_call = payload.get("toolCall") or {}
    if tool_call.get("name") != "read_file":
        sys.stdout.write("{}\n")
        return

    args = tool_call.get("args") or {}
    if not isinstance(args, dict):
        sys.stdout.write("{}\n")
        return

    cwd = str(payload.get("cwd") or "")
    sys.stdout.write(json.dumps(evaluate(args, cwd)) + "\n")


if __name__ == "__main__":
    main()
