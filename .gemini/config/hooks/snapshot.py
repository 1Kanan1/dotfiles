#!/usr/bin/env python3
"""PreToolUse hook: back up target files to ~/.cache/agy-backups before destructive commands or file edits."""

import contextlib
import glob
import json
import os
import re
import shlex
import shutil
import subprocess
import sys
import time
import traceback

BACKUP_ROOT = os.path.expanduser("~/.cache/agy-backups")
MAX_AGE_DAYS = 14
PRUNE_INTERVAL_SECS = 3600
MAX_FILE_BYTES = 50 * 1024 * 1024
MAX_TOTAL_BYTES = 200 * 1024 * 1024
MAX_FILES = 2000
SKIP_DIRS = {".git", "node_modules", ".next", "dist", ".venv", "target"}
REDIRECT_RE = re.compile(
    r"""(?:^|[^<])(?:>>|>\||>)\s*(?:"([^"]+)"|'([^']+)'|([^\s>&|;]+))"""
)


def tokenize(cmd: str) -> list[str]:
    try:
        return shlex.split(cmd)
    except ValueError:
        return cmd.split()


def split_segments(cmd: str) -> list[str]:
    return re.split(r"\s*(?:&&|\|\||;|\||\n)\s*", cmd)


def resolve_target(raw: str, cwd: str) -> str:
    return os.path.normpath(os.path.join(cwd, os.path.expanduser(raw.strip("'\""))))


def expand_target(raw: str, workdir: str) -> list[str]:
    p = resolve_target(raw, workdir)
    if glob.has_magic(p):
        return [os.path.normpath(m) for m in glob.glob(p)]
    return [p]


def is_inside_backup_root(path: str) -> bool:
    norm = os.path.normpath(path)
    roots = {os.path.normpath(BACKUP_ROOT), os.path.realpath(BACKUP_ROOT)}
    return any(norm == r or norm.startswith(r + os.sep) for r in roots)


def log_error(exc: Exception) -> None:
    with contextlib.suppress(OSError):
        os.makedirs(BACKUP_ROOT, mode=0o700, exist_ok=True)
        with open(os.path.join(BACKUP_ROOT, "errors.log"), "a", encoding="utf-8") as f:
            f.write(f"[{time.strftime('%Y-%m-%d %H:%M:%S')}] {exc}\n")
            traceback.print_exc(file=f)


def operands_only(args: list[str]) -> list[str]:
    """Return positional arguments, respecting `--` end-of-flags."""
    out: list[str] = []
    after_dash = False
    for a in args:
        if not after_dash and a == "--":
            after_dash = True
            continue
        if after_dash or not a.startswith("-"):
            out.append(a)
    return out


def git_dirty_targets(cwd: str, *, include_ignored: bool = False) -> list[str]:
    top = subprocess.run(
        ["git", "-C", cwd, "rev-parse", "--show-toplevel"],
        capture_output=True,
        text=True,
        timeout=3,
        check=False,
    )
    if top.returncode != 0:
        return []
    repo_root = top.stdout.strip()
    cmd = ["git", "-C", repo_root, "status", "--porcelain=v1", "-z"]
    if include_ignored:
        cmd.append("--ignored")
    res = subprocess.run(
        cmd,
        capture_output=True,
        text=True,
        timeout=3,
        check=False,
    )
    if res.returncode != 0:
        return []
    targets: list[str] = []
    entries = res.stdout.split("\0")
    i = 0
    while i < len(entries):
        entry = entries[i]
        i += 1
        if len(entry) <= 3:
            continue
        status = entry[:2]
        targets.append(os.path.normpath(os.path.join(repo_root, entry[3:])))
        if "R" in status or "C" in status:
            i += 1
    return targets


def collect_targets(cmd: str, cwd: str) -> tuple[list[str], str]:
    targets: list[str] = []
    labels: list[str] = []
    workdir = cwd

    for seg in split_segments(cmd):
        for match in REDIRECT_RE.finditer(seg):
            raw_dest = match.group(1) or match.group(2) or match.group(3)
            if not raw_dest or raw_dest == "/dev/null":
                continue
            p = resolve_target(raw_dest, workdir)
            if os.path.lexists(p):
                targets.append(p)
                labels.append("redirect")

        tokens = tokenize(seg)
        while tokens and re.match(r"^[A-Za-z_][A-Za-z0-9_]*=", tokens[0]):
            tokens = tokens[1:]
        if not tokens:
            continue
        prog = os.path.basename(tokens[0])
        args = tokens[1:]

        if prog == "cd" and args:
            workdir = resolve_target(args[0], workdir)
            continue

        if prog in {"rm", "trash", "rimraf"}:
            for a in operands_only(args):
                targets.extend(expand_target(a, workdir))
            labels.append(prog)
        elif prog == "mv":
            operands = operands_only(args)
            if len(operands) >= 2:
                dst = resolve_target(operands[-1], workdir)
                dst_is_dir = os.path.isdir(dst)
                for src in operands[:-1]:
                    for src_path in expand_target(src, workdir):
                        targets.append(src_path)
                        if dst_is_dir:
                            overwritten = os.path.join(dst, os.path.basename(src_path))
                            if os.path.lexists(overwritten):
                                targets.append(overwritten)
                if os.path.lexists(dst) and not dst_is_dir:
                    targets.append(dst)
                labels.append("mv")
        elif prog == "find" and any(a == "-delete" for a in args):
            roots = [a for a in args if not a.startswith("-")]
            targets.append(resolve_target(roots[0] if roots else ".", workdir))
            labels.append("find-delete")
        elif prog == "git" and args:
            git_cwd = workdir
            rest = args
            while len(rest) >= 2 and rest[0] == "-C":
                git_cwd = resolve_target(rest[1], git_cwd)
                rest = rest[2:]
            if not rest:
                continue
            sub = rest[0]
            sub_args = rest[1:]
            if (
                (sub == "reset" and "--hard" in sub_args)
                or sub == "restore"
                or (sub == "checkout" and "--" in sub_args)
                or (
                    sub == "clean"
                    and any("f" in a for a in sub_args if a.startswith("-"))
                )
            ):
                include_ignored = sub == "clean" and any(
                    "x" in a.lower() for a in sub_args if a.startswith("-")
                )
                targets.extend(
                    git_dirty_targets(git_cwd, include_ignored=include_ignored)
                )
                labels.append(f"git-{sub}")

    label = "-".join(dict.fromkeys(labels))[:40] or "cmd"
    return list(dict.fromkeys(targets)), label


def prune_old_backups() -> None:
    if not os.path.isdir(BACKUP_ROOT):
        return
    marker = os.path.join(BACKUP_ROOT, ".last_prune")
    now = time.time()
    try:
        if now - os.path.getmtime(marker) < PRUNE_INTERVAL_SECS:
            return
    except OSError:
        pass

    cutoff = now - MAX_AGE_DAYS * 86400
    for entry in os.scandir(BACKUP_ROOT):
        if entry.name in {"errors.log", ".last_prune"}:
            continue
        try:
            if entry.stat(follow_symlinks=False).st_mtime < cutoff:
                if entry.is_dir(follow_symlinks=False):
                    shutil.rmtree(entry.path, ignore_errors=True)
                else:
                    os.unlink(entry.path)
        except OSError:
            pass
    try:
        with open(marker, "w", encoding="utf-8"):
            pass
    except OSError:
        pass


def backup_targets(
    targets: list[str], cwd: str, label: str, meta: dict | None = None
) -> None:
    existing = [
        t for t in targets if os.path.lexists(t) and not is_inside_backup_root(t)
    ]
    if not existing:
        return

    prune_old_backups()
    day = time.strftime("%Y%m%d")
    clock = time.strftime("%H%M%S")
    stamp = f"{day}-{clock}"
    project = re.sub(
        r"[^A-Za-z0-9._-]+", "_", os.path.basename(os.path.normpath(cwd)) or "root"
    )[:32]
    dest_root = os.path.join(
        BACKUP_ROOT, f"{day}-{project}", f"{clock}-{os.getpid()}-{label}"
    )
    files_root = os.path.join(dest_root, "files")
    os.makedirs(BACKUP_ROOT, mode=0o700, exist_ok=True)
    os.makedirs(files_root, exist_ok=True)

    total_bytes = 0
    total_files = 0
    copied: list[str] = []
    skipped: list[dict[str, str]] = []
    truncated = False
    complete = False

    def copy_one(src: str, dst: str) -> None:
        nonlocal total_bytes, total_files, truncated
        if total_files >= MAX_FILES or total_bytes >= MAX_TOTAL_BYTES:
            truncated = True
            return
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        if os.path.islink(src):
            if os.path.lexists(dst):
                os.unlink(dst)
            os.symlink(os.readlink(src), dst)
            copied.append(src)
            total_files += 1
            return
        size = os.path.getsize(src)
        if size > MAX_FILE_BYTES or total_bytes + size > MAX_TOTAL_BYTES:
            skipped.append({"path": src, "reason": "size_limit"})
            return
        shutil.copy2(src, dst)
        copied.append(src)
        total_bytes += size
        total_files += 1

    try:
        for src in existing:
            if total_files >= MAX_FILES or total_bytes >= MAX_TOTAL_BYTES:
                truncated = True
                break
            rel = (
                os.path.relpath(src, cwd)
                if src.startswith(cwd + os.sep)
                else src.lstrip(os.sep)
            )
            dst = os.path.join(files_root, rel)
            if os.path.isdir(src) and not os.path.islink(src):
                for root, dirs, files in os.walk(src):
                    dirs[:] = [d for d in dirs if d not in SKIP_DIRS]
                    for fname in files:
                        if total_files >= MAX_FILES or total_bytes >= MAX_TOTAL_BYTES:
                            truncated = True
                            break
                        full_src = os.path.join(root, fname)
                        rel_sub = os.path.relpath(full_src, src)
                        copy_one(full_src, os.path.join(dst, rel_sub))
                    if truncated:
                        break
            else:
                copy_one(src, dst)
        complete = True
    finally:
        manifest = {
            "timestamp": stamp,
            "cwd": cwd,
            "label": label,
            "complete": complete,
            "truncated": truncated,
            "copied_count": len(copied),
            "skipped": skipped,
            "targets": existing,
            **(meta or {}),
        }
        with open(os.path.join(dest_root, "manifest.json"), "w", encoding="utf-8") as f:
            json.dump(manifest, f, indent=2)


def main() -> None:
    try:
        payload = json.load(sys.stdin)
        tool_call = payload.get("toolCall") or {}
        name = tool_call.get("name")
        args = tool_call.get("args") or {}
        cwd = payload.get("cwd") or os.getcwd()

        if name == "run_command":
            cmd = args.get("CommandLine") or ""
            targets, label = collect_targets(cmd, cwd)
            if targets:
                backup_targets(targets, cwd, label, meta={"tool": name, "command": cmd})
        elif name in {"write_file", "edit_file"}:
            raw_path = (
                args.get("Path")
                or args.get("TargetFile")
                or args.get("AbsolutePath")
                or args.get("path")
                or ""
            )
            if raw_path:
                backup_targets(
                    [resolve_target(raw_path, cwd)], cwd, name, meta={"tool": name}
                )
    except Exception as exc:  # noqa: BLE001
        log_error(exc)

    print(json.dumps({"decision": "allow"}))


if __name__ == "__main__":
    main()
