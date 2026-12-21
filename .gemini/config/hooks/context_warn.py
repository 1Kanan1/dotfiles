#!/usr/bin/env python3
"""Stop hook: warn the user once at 200k and 300k context tokens (0 model tokens)."""

from __future__ import annotations

import hashlib
import json
import os
import sys
import tempfile

WARN_TOKENS = 200_000
HIGH_TOKENS = 300_000
TAIL_BYTES = 131_072


def read_latest_tokens(transcript_path: str) -> int:
    """Return input_tokens + cache_read_tokens from the latest PLANNER_RESPONSE."""
    if not transcript_path or not os.path.isfile(transcript_path):
        return 0
    try:
        size = os.path.getsize(transcript_path)
        with open(transcript_path, "rb") as f:
            if size > TAIL_BYTES:
                f.seek(size - TAIL_BYTES)
                f.readline()  # drop partial line after mid-file seek
            lines = f.read().splitlines()
    except OSError:
        return 0

    for raw in reversed(lines):
        if b"PLANNER_RESPONSE" not in raw:
            continue
        try:
            obj = json.loads(raw)
        except (json.JSONDecodeError, UnicodeDecodeError):
            continue
        if obj.get("type") != "PLANNER_RESPONSE":
            continue
        inp = int(obj.get("input_tokens") or 0)
        cached = int(obj.get("cache_read_tokens") or 0)
        total = inp + cached
        if total > 0:
            return total
    return 0


def state_path(key: str) -> str:
    digest = hashlib.sha256(key.encode("utf-8")).hexdigest()[:12]
    return os.path.join(tempfile.gettempdir(), f"agy-context-warn-{digest}.txt")


def read_tier(path: str) -> int:
    try:
        with open(path, encoding="utf-8") as f:
            return int(f.read().strip() or "0")
    except (OSError, ValueError):
        return 0


def write_tier(path: str, tier: int) -> None:
    try:
        with open(path, "w", encoding="utf-8") as f:
            f.write(str(tier))
    except OSError:
        pass


def evaluate(payload: dict) -> dict:
    if payload.get("continuationActive"):
        return {}
    reason = payload.get("terminationReason", "")
    if reason and reason != "NO_TOOL_CALL":
        return {}

    transcript = payload.get("transcriptPath", "")
    tokens = read_latest_tokens(transcript)
    if tokens <= 0:
        return {}

    tier = 2 if tokens >= HIGH_TOKENS else (1 if tokens >= WARN_TOKENS else 0)
    key = payload.get("conversationId") or transcript
    spath = state_path(key)
    prev_tier = read_tier(spath)

    if tier == 0:
        if prev_tier > 0:
            write_tier(spath, 0)
        return {}

    if tier <= prev_tier:
        return {}

    write_tier(spath, tier)
    k = tokens // 1000
    if tier == 2:
        msg = f"**Context at {k}k tokens (high).** Start a fresh session or run `/compact` before quality drops."
    else:
        msg = f"**Context at {k}k tokens.** Good point to finish this task and start a fresh session, or run `/compact`."

    return {
        "injectSteps": [
            {
                "systemMessage": {
                    "systemMessage": "",
                    "metadata": {"user_markdown": msg},
                }
            }
        ],
        "terminationBehavior": "",
    }


def main() -> None:
    try:
        payload = json.load(sys.stdin)
    except (json.JSONDecodeError, OSError):
        print("{}")
        return
    print(json.dumps(evaluate(payload)))


if __name__ == "__main__":
    main()
