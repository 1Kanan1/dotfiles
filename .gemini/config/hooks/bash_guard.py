#!/usr/bin/env python3
"""PreToolUse hook for run_command: strips redundant cd, blocks shell file reads/loops, and rewrites common find/recursive grep to fd/rg."""

from __future__ import annotations

import json
import os
import re
import shlex
import sys

_CTRL_OPS = {"&&", "||", ";"}
_REDIR_TOKENS = {">", ">>", "<", "<<", "<&", ">&", "&>", "&>>", "1>", "1>>"}
_SUBSHELL_TOKENS = ("$(", "`", "<<", "<(", ">(")
_LOOP_RE = re.compile(r"(?:^|[;|&({\n])\s*(?:for|while|until)\b.*?\bdo\b(.*?)\bdone\b", re.DOTALL)
_LOOP_CMD_PREFIX = (
    r"(?:^|[;&({\n]|\|\||\b(?:then|else|do|if|elif)\b)\s*"
    r"(?:[A-Za-z_][A-Za-z0-9_]*=\S*\s+)*"
    r"(?:(?:command|time|nohup|env)\s+)*"
    r"(?:/[\w./-]*/)?"
)
_LOOP_INSPECT_CMD_RE = re.compile(_LOOP_CMD_PREFIX + r"(cat|head|tail|sed|awk|nl|bat)\b")
_LOOP_GREP_CMD_RE = re.compile(_LOOP_CMD_PREFIX + r"(grep|egrep|fgrep)\b")
_AFTER_DONE_REDIR_RE = re.compile(r"^\s*(?:2>\s*(?:/dev/null|&1)\s*)*(?:[01]?>>?|&>>?)")
_SED_STMT_RE = re.compile(r"^(?:\d+(?:,(?:\d+|\$))?|/[^/\n]+/)(?:p|q)$")
_ENV_ASSIGN_RE = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*=.*$")
_BRE_UNSAFE_RE = re.compile(r"[()+?{}|]|\\[<>\d]")
_ERE_UNSAFE_RE = re.compile(r"\\[<>\d]")

_INSPECT_XARGS = {"cat", "head", "tail", "sed", "nl", "bat"}
_GREP_CMDS = {"grep", "egrep", "fgrep"}
_READ_LIMITERS = {"head", "tail", "grep", "rg", "wc", "sort"}
_FIND_TYPES = {"f", "d", "l", "s", "p", "b", "c"}
_IGNORED_PATH_SEGMENTS = {"node_modules", "vendor"}
_FIND_ONLY_FLAGS = {
    "-delete", "-exec", "-execdir", "-ok", "-okdir", "-perm", "-newer", "-anewer",
    "-cnewer", "-o", "-or", "-not", "!", "(", ")", "-printf", "-fprintf", "-fls",
    "-fprint", "-fprint0", "-inum", "-links", "-atime", "-amin", "-ctime", "-cmin", "-prune",
}
_GREP_BOOL_FLAGS = {
    "i": "-i", "v": "-v", "w": "-w", "x": "-x", "c": "-c", "l": "-l", "n": "-n",
    "o": "-o", "q": "-q", "H": "-H", "h": "--no-filename", "s": "--no-messages",
    "--ignore-case": "-i", "--invert-match": "-v", "--word-regexp": "-w",
    "--line-regexp": "-x", "--count": "-c", "--files-with-matches": "-l",
    "--line-number": "-n", "--only-matching": "-o", "--quiet": "-q", "--silent": "-q",
    "--with-filename": "-H", "--no-filename": "--no-filename", "--no-messages": "--no-messages",
}
_GREP_NUM_FLAGS = {
    "m": "-m", "A": "-A", "B": "-B", "C": "-C",
    "--max-count": "-m", "--after-context": "-A", "--before-context": "-B", "--context": "-C",
}
_GREP_MODE_FLAGS = {
    "E": "ere", "F": "fixed", "G": "bre",
    "--extended-regexp": "ere", "--fixed-strings": "fixed", "--basic-regexp": "bre",
}


def _tokenize(command: str) -> list[str] | None:
    if any(s in command for s in _SUBSHELL_TOKENS):
        return None
    lexer = shlex.shlex(command, posix=True, punctuation_chars=";&|><")
    lexer.whitespace_split = True
    try:
        return list(lexer)
    except ValueError:
        return None


def _in_open_find_exec(stage: list[str]) -> bool:
    exe, args = _unwrap_stage(stage) if stage else ("", [])
    if exe != "find":
        return False
    in_exec = False
    for a in args:
        if a in {"-exec", "-execdir"}:
            in_exec = True
        elif in_exec and a in {";", "+"}:
            in_exec = False
    return in_exec


def _split_clauses(tokens: list[str]) -> list[tuple[list[list[str]], bool]] | None:
    clauses: list[tuple[list[list[str]], bool]] = []
    pipeline: list[list[str]] = []
    stage: list[str] = []
    has_redir = False
    i = 0
    while i < len(tokens):
        tok = tokens[i]
        if tok == ";" and _in_open_find_exec(stage):
            stage.append(tok)
        elif tok in _CTRL_OPS or tok == "|":
            if not stage:
                return None
            pipeline.append(stage)
            stage = []
            if tok != "|":
                clauses.append((pipeline, has_redir))
                pipeline, has_redir = [], False
        elif tok in _REDIR_TOKENS or (len(tok) >= 2 and tok[0].isdigit() and tok[1] in "><"):
            if tok == "2>" and i + 1 < len(tokens) and tokens[i + 1] == "/dev/null":
                i += 2
                continue
            if tok == "2>&" and i + 1 < len(tokens) and tokens[i + 1] == "1":
                i += 2
                continue
            if tok not in {"2>&1", "2>/dev/null"}:
                has_redir = True
        else:
            stage.append(tok)
        i += 1
    if stage:
        pipeline.append(stage)
        clauses.append((pipeline, has_redir))
    elif pipeline:
        return None
    return clauses


def _strip_redundant_cd(command: str, cwd: str) -> tuple[str, bool]:
    if not cwd:
        return command, False
    m = re.match(r"^\s*cd\s+(.+?)\s*(&&|;)\s*(.+)$", command, re.DOTALL)
    if not m:
        return command, False
    try:
        parts = shlex.split(m.group(1))
    except ValueError:
        return command, False
    if len(parts) != 1:
        return command, False
    raw = os.path.expanduser(parts[0])
    resolved = os.path.realpath(raw if os.path.isabs(raw) else os.path.join(cwd, raw))
    return (m.group(3), True) if resolved == os.path.realpath(cwd) else (command, False)


def _unwrap_stage(stage: list[str]) -> tuple[str, list[str]]:
    i = 0
    while i < len(stage):
        tok = stage[i]
        if _ENV_ASSIGN_RE.match(tok):
            i += 1
            continue
        base = os.path.basename(tok)
        if base in {"command", "time", "nohup", "env", "nice"}:
            i += 1
            while i < len(stage):
                arg = stage[i]
                if arg == "--":
                    i += 1
                    break
                if (base == "env" and arg in {"-u", "-C", "-S"}) or (base == "nice" and arg == "-n"):
                    i += 2
                elif arg.startswith("-") or (base == "env" and _ENV_ASSIGN_RE.match(arg)):
                    i += 1
                else:
                    break
            continue
        return base, stage[i + 1 :]
    return "", []


def _has_operands(args: list[str], value_flags: set[str]) -> bool:
    i = 0
    while i < len(args):
        a = args[i]
        if a == "--":
            return i + 1 < len(args)
        if a.startswith("-") and a != "-":
            i += 1 if any(a.startswith(f"{vf}=") for vf in value_flags) else (2 if a in value_flags else 1)
            continue
        return True
    return False


def _is_sed_print(args: list[str]) -> bool:
    if any(a.startswith(("-i", "--in-place", "-f", "--file")) for a in args):
        return False
    if not any(a == "-n" or (a.startswith("-") and not a.startswith("--") and "n" in a) for a in args):
        return False
    scripts, files, i = [], [], 0
    while i < len(args):
        a = args[i]
        if a in {"-e", "--expression"} and i + 1 < len(args):
            scripts.append(args[i + 1])
            i += 2
        elif a.startswith("-"):
            i += 1
        else:
            parts = [p.strip() for p in a.split(";") if p.strip()]
            (scripts if not scripts and parts and all(_SED_STMT_RE.match(p) for p in parts) else files).append(a)
            i += 1
    return bool(scripts and files) and all(
        _SED_STMT_RE.match(p.strip()) for s in scripts for p in s.split(";") if p.strip()
    )


def _is_awk_read(args: list[str]) -> bool:
    if any(a.startswith("-i") or a in {"-f", "--file"} for a in args):
        return False
    programs, files, i = [], [], 0
    while i < len(args):
        a = args[i]
        if a in {"-F", "-v"} and i + 1 < len(args):
            i += 2
        elif a.startswith("-"):
            i += 1
        else:
            (files if programs else programs).append(a)
            i += 1
    return bool(programs and files) and not re.search(r"\bsystem\s*\(|>>?|\|", programs[0])


def _xargs_inspect_target(stage: list[str]) -> str | None:
    exe, args = _unwrap_stage(stage)
    if exe != "xargs":
        return None
    i = 0
    while i < len(args):
        a = args[i]
        if a in {"-I", "-n", "-P", "-L", "-s", "-d", "-E"}:
            i += 2
        elif a.startswith("-"):
            i += 1
        else:
            target = os.path.basename(a)
            return target if target in _INSPECT_XARGS or target in _GREP_CMDS else None
    return None


def _find_exec_grep(exe: str, args: list[str]) -> str | None:
    flags = {"-exec", "-execdir"} if exe == "find" else {"-x", "-X", "--exec", "--exec-batch"}
    for i, a in enumerate(args):
        if a in flags and i + 1 < len(args):
            target = os.path.basename(args[i + 1])
            if target in _GREP_CMDS:
                return target
    return None


def _is_env_target(raw: str) -> bool:
    if raw.startswith(("--exclude", "!")):
        return False
    if ".env*" in raw:
        return True
    name = os.path.basename(raw.strip().strip("'\"").rstrip("/"))
    return bool(name) and not name.endswith(".example") and (name == ".env" or name.startswith(".env."))


def _args_target_env(args: list[str]) -> bool:
    for i, a in enumerate(args):
        if i > 0 and args[i - 1] == "--exclude":
            continue
        if _is_env_target(a):
            return True
    return False


def _has_hidden_segment(path: str) -> bool:
    return any(p.startswith(".") and p not in {".", ".."} for p in path.split("/"))


def _is_recursive_grep(args: list[str]) -> bool:
    for a in args:
        if a == "--":
            return False
        if a in {"-r", "-R", "--recursive", "--dereference-recursive"}:
            return True
        if a.startswith("-") and not a.startswith("--"):
            for ch in a[1:]:
                if ch in {"r", "R"}:
                    return True
                if ch in {"e", "f", "m", "A", "B", "C", "d"}:
                    break
    return False


def _translate_find_to_fd(args: list[str]) -> list[str] | None:
    i, paths = 0, []
    while i < len(args) and not args[i].startswith("-") and args[i] not in {"!", "("}:
        if any(ch in args[i] for ch in "*?["):
            return None
        paths.append(args[i])
        i += 1

    name_globs: list[tuple[str, bool]] = []
    excludes, types, extra = [], [], []
    while i < len(args):
        tok = args[i]
        if tok in {"-a", "-and", "-print"}:
            i += 1
        elif tok == "-print0":
            extra.append("-0")
            i += 1
        elif tok in {"-maxdepth", "-mindepth"} and i + 1 < len(args) and args[i + 1].isdigit():
            extra.extend(["-d" if tok == "-maxdepth" else "--min-depth", args[i + 1]])
            i += 2
        elif tok == "-type" and i + 1 < len(args):
            parts = args[i + 1].split(",")
            if not parts or not all(t in _FIND_TYPES for t in parts):
                return None
            types.extend(parts)
            i += 2
        elif tok in {"-name", "-iname"} and i + 1 < len(args):
            name_globs.append((args[i + 1], tok == "-iname"))
            i += 2
        elif tok in {"-not", "!"} and i + 2 < len(args) and args[i + 1] in {"-name", "-path", "-wholename"}:
            ex = args[i + 2]
            if args[i + 1] != "-name":
                ex = ex.removeprefix("./")
                if len(paths) == 1 and paths[0] != ".":
                    ex = ex.removeprefix(paths[0].rstrip("/") + "/")
                ex = "**/" + ex[2:] if ex.startswith("*/") else ex
                ex = ex[:-2] + "/**" if ex.endswith("/*") else ex
            excludes.append(ex)
            i += 3
        else:
            return None

    case_modes = {ic for _, ic in name_globs}
    if len(case_modes) > 1 or any(_is_env_target(x) for x in paths + [g for g, _ in name_globs]):
        return None

    hidden = any(_has_hidden_segment(p) for p in paths) or any(
        g.startswith(".") or "/." in g for g, _ in name_globs
    )
    no_ignore = any(seg in _IGNORED_PATH_SEGMENTS for p in paths for seg in p.split("/"))
    cmd = ["fd"]
    if hidden:
        cmd.extend(["-H", "--exclude=.env*"])
    if no_ignore:
        cmd.append("-I")
    for t in types:
        cmd.extend(["-t", t])
    cmd.extend(extra)
    for ex in excludes:
        cmd.extend(["-E", ex])
    if name_globs:
        cmd.extend(["-g", "-i" if next(iter(case_modes)) else "-s"])
        for g, _ in name_globs[1:]:
            cmd.extend(["--and", g])
    for p in ([] if paths == ["."] else paths):
        cmd.extend(["--search-path", p])
    if name_globs:
        if name_globs[0][0].startswith("-"):
            cmd.append("--")
        cmd.append(name_globs[0][0])
    return cmd


def _translate_recursive_grep_to_rg(exe: str, args: list[str]) -> list[str] | None:
    if not _is_recursive_grep(args):
        return None
    mode = "fixed" if exe == "fgrep" else "ere" if exe == "egrep" else "bre"
    patterns, paths, includes, excludes, exclude_dirs, flags = [], [], [], [], [], []
    follow = after_dash = False
    i = 0

    def add_flag(f: str) -> None:
        if f not in flags:
            flags.append(f)

    while i < len(args):
        tok = args[i]
        if after_dash or not tok.startswith("-") or tok == "-":
            paths.append(tok)
        elif tok == "--":
            after_dash = True
        elif tok.startswith("--"):
            opt, has_val, val = tok.partition("=")
            if opt in _GREP_MODE_FLAGS:
                mode = _GREP_MODE_FLAGS[opt]
            elif opt == "--recursive":
                pass
            elif opt == "--dereference-recursive":
                follow = True
            elif opt in _GREP_BOOL_FLAGS:
                add_flag(_GREP_BOOL_FLAGS[opt])
            elif opt in _GREP_NUM_FLAGS or opt in {"--regexp", "--include", "--exclude", "--exclude-dir"}:
                if not has_val:
                    if i + 1 >= len(args):
                        return None
                    i += 1
                    val = args[i]
                if opt in _GREP_NUM_FLAGS:
                    if not val.isdigit():
                        return None
                    flags.extend([_GREP_NUM_FLAGS[opt], val])
                else:
                    {"--regexp": patterns, "--include": includes, "--exclude": excludes, "--exclude-dir": exclude_dirs}[opt].append(val)
            else:
                return None
        else:
            for j, ch in enumerate(tok[1:], 1):
                if ch in _GREP_MODE_FLAGS:
                    mode = _GREP_MODE_FLAGS[ch]
                elif ch in {"r", "I"}:
                    pass
                elif ch == "R":
                    follow = True
                elif ch in _GREP_BOOL_FLAGS:
                    add_flag(_GREP_BOOL_FLAGS[ch])
                elif ch == "e" or ch in _GREP_NUM_FLAGS:
                    val = tok[j + 1 :]
                    if not val:
                        if i + 1 >= len(args):
                            return None
                        i += 1
                        val = args[i]
                    if ch == "e":
                        patterns.append(val)
                    elif val.isdigit():
                        flags.extend([_GREP_NUM_FLAGS[ch], val])
                    else:
                        return None
                    break
                else:
                    return None
        i += 1

    if not patterns:
        if not paths:
            return None
        patterns.append(paths.pop(0))
    if any(_is_env_target(p) for p in paths + includes):
        return None
    if any(
        (mode == "bre" and _BRE_UNSAFE_RE.search(p)) or (mode == "ere" and _ERE_UNSAFE_RE.search(p))
        for p in patterns
    ):
        return None

    hidden = any(_has_hidden_segment(p) for p in paths) or any(g.startswith(".") or "/." in g for g in includes)
    no_ignore = any(seg in _IGNORED_PATH_SEGMENTS for p in paths for seg in p.split("/"))
    cmd = ["rg"]
    if mode == "fixed":
        cmd.append("-F")
    if follow:
        cmd.append("-L")
    if hidden:
        cmd.extend(["--hidden", "-g", "!.env*"])
    if no_ignore:
        cmd.append("--no-ignore")
    cmd.extend(flags)
    if includes:
        if all("/" not in g and ":" not in g for g in includes):
            for g in includes:
                cmd.extend(["--type-add", f"inc:{g}"])
            cmd.extend(["-t", "inc"])
        else:
            for g in includes:
                cmd.extend(["-g", g])
    for g in excludes:
        cmd.extend(["-g", f"!{g}"])
    for d in exclude_dirs:
        if cleaned := d.strip("/"):
            cmd.extend(["-g", f"!{cleaned}/"])

    clean_paths = [] if paths == ["."] else paths
    if len(patterns) > 1 or any(p.startswith("-") for p in patterns):
        for pat in patterns:
            cmd.extend(["-e", pat])
    else:
        cmd.append(patterns[0])
    if any(p.startswith("-") and p != "-" for p in clean_paths):
        cmd.append("--")
    cmd.extend(clean_paths)
    return cmd


def _strip_quoted(command: str) -> str:
    out, i, n, quote = [], 0, len(command), None
    while i < n:
        ch = command[i]
        if quote != "'" and ch == "\\" and i + 1 < n:
            out.append("  ")
            i += 2
            continue
        if quote is None and ch in {"'", '"'}:
            quote = ch
            out.append(ch)
        elif quote == ch:
            quote = None
            out.append(ch)
        else:
            out.append(ch if quote is None else " ")
        i += 1
    return "".join(out)


def _rewrite_stages(command: str) -> tuple[str, bool]:
    if any(s in command for s in _SUBSHELL_TOKENS):
        return command, False
    unquoted = _strip_quoted(command)
    spans, start, i, n = [], 0, 0, len(unquoted)
    while i < n:
        if unquoted[i] in {"|", "&", ";", "\n"}:
            spans.append((start, i))
            i += 2 if i + 1 < n and unquoted[i : i + 2] in {"||", "&&"} else 1
            start = i
        else:
            i += 1
    spans.append((start, n))

    out, last, changed = [], 0, False
    for s, e in spans:
        raw = command[s:e]
        if not raw.strip() or "$" in raw:
            continue
        if any(c in re.sub(r"\s*2>\s*/dev/null\b", "", unquoted[s:e]) for c in (">", "<")):
            continue
        try:
            tokens = shlex.split(re.sub(r"\s*2>\s*/dev/null\b", "", raw).strip())
        except ValueError:
            continue
        if not tokens:
            continue
        exe, args = _unwrap_stage(tokens)
        head = os.path.basename(tokens[0])
        rewritten = (
            _translate_find_to_fd(args)
            if exe == "find" and head == "find"
            else _translate_recursive_grep_to_rg(exe, args)
            if exe in _GREP_CMDS and head in _GREP_CMDS
            else None
        )
        if rewritten is None:
            continue
        lead_ws = len(raw) - len(raw.lstrip())
        trail_ws = len(raw) - len(raw.rstrip())
        out.extend([command[last : s + lead_ws], shlex.join(rewritten)])
        last = e - trail_ws
        changed = True
    if not changed:
        return command, False
    out.append(command[last:])
    return "".join(out), True


def _check_pipeline(pipeline: list[list[str]], has_redir: bool) -> str | None:
    if not pipeline or has_redir:
        return None
    exe, args = _unwrap_stage(pipeline[0])
    if not exe:
        return None
    tail_exes = {_unwrap_stage(s)[0] for s in pipeline[1:]}
    limit_only = not tail_exes or tail_exes.issubset(_READ_LIMITERS)

    if limit_only:
        if exe == "cat" and _has_operands(args, set()) and not any(
            a in {"-A", "-v", "-e", "-E", "-t", "-T", "--show-all", "--show-nonprinting"} for a in args
        ):
            return "Use read_file (batch multiple files in parallel in one turn) instead of shell cat."
        if exe == "head" and _has_operands(args, {"-n", "--lines", "-c", "--bytes"}):
            return "Use read_file (with StartLine/EndLine) instead of shell head."
        if exe == "tail" and _has_operands(args, {"-n", "--lines", "-c", "--bytes"}) and not any(
            a in {"-f", "-F", "--follow", "--retry"} for a in args
        ):
            return "Use read_file instead of shell tail."
        if exe == "sed" and _is_sed_print(args):
            return "Use read_file (with StartLine/EndLine) instead of shell sed -n."
        if exe in {"nl", "bat", "less", "more"} and _has_operands(args, {"-n", "-w", "-s", "-b", "-l"}):
            return f"Use read_file (returns numbered lines) instead of shell {exe}."
        if exe == "awk" and _is_awk_read(args):
            return "Use read_file or rg instead of shell awk."

    if exe in {"find", "fd"}:
        if exec_target := _find_exec_grep(exe, args):
            return f"Use rg directly instead of {exe} exec {exec_target}."
        if len(pipeline) >= 2 and (xargs_target := _xargs_inspect_target(pipeline[1])):
            if xargs_target in _GREP_CMDS:
                return f"Use rg directly instead of {exe} | xargs {xargs_target}."
            return f"Use fd and parallel read_file instead of {exe} | xargs {xargs_target}."
        if (
            exe == "find"
            and limit_only
            and not any(a in _FIND_ONLY_FLAGS or a.startswith("-newer") for a in args)
            and not _args_target_env(args)
        ):
            return "Use fd instead of plain find (fd is faster and respects .gitignore)."

    if exe in _GREP_CMDS and _is_recursive_grep(args) and not _args_target_env(args):
        return "Use rg instead of recursive grep (rg skips .gitignore/vendor/node_modules)."

    return None


def _check_loops(command: str) -> str | None:
    unquoted = _strip_quoted(command)
    for m in _LOOP_RE.finditer(unquoted):
        body = m.group(1)
        cleaned = re.sub(r"\(\([^)]*\)\)|\[\[[^\]]*\]\]|2>\s*(?:/dev/null|&1)", "", body)
        if ">" in cleaned or _AFTER_DONE_REDIR_RE.match(unquoted[m.end() :]):
            continue
        if _LOOP_INSPECT_CMD_RE.search(body) and not re.search(r"\bsed\b[^\n]*\s-i\b", body):
            return "Do not read files in a shell loop; emit parallel read_file calls in one turn."
        if _LOOP_GREP_CMD_RE.search(body):
            return "Do not run grep in a shell loop; use rg directly."
    return None


def _check_all_clauses(command: str, skip_rewritable: bool = False) -> str | None:
    tokens = _tokenize(command)
    clauses = _split_clauses(tokens) if tokens is not None else None
    if clauses is None:
        return None
    for pipeline, has_redir in clauses:
        if reason := _check_pipeline(pipeline, has_redir):
            if skip_rewritable and reason.startswith(
                ("Use fd instead of plain find", "Use rg instead of recursive grep")
            ):
                continue
            return reason
    return None


def evaluate(command: str, cwd: str) -> dict[str, object]:
    stripped, cd_changed = _strip_redundant_cd(command, cwd)
    if reason := _check_loops(stripped):
        return {"decision": "deny", "reason": reason}
    if reason := _check_all_clauses(stripped, skip_rewritable=True):
        return {"decision": "deny", "reason": reason}
    rewritten, stage_changed = _rewrite_stages(stripped)
    if reason := _check_all_clauses(rewritten):
        return {"decision": "deny", "reason": reason}
    if stage_changed or cd_changed:
        return {"decision": "allow", "overwrite": {"CommandLine": rewritten}}
    return {"decision": "allow"}


def main() -> None:
    try:
        payload = json.load(sys.stdin)
    except (json.JSONDecodeError, OSError):
        sys.stdout.write("{}\n")
        return
    command = ((payload.get("toolCall") or {}).get("args") or {}).get("CommandLine")
    if not isinstance(command, str) or not command.strip():
        sys.stdout.write("{}\n")
        return
    sys.stdout.write(json.dumps(evaluate(command, str(payload.get("cwd") or ""))) + "\n")


if __name__ == "__main__":
    main()
