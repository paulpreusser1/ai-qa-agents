#!/usr/bin/env python3
"""
PreToolUse(Bash) hook: stops any agent from committing in ai-qa-agents.

Reads the hook payload on stdin. Exit 2 blocks the tool call and hands the
one-line reason on stderr back to the agent. Any other outcome exits 0.

The rule (CLAUDE.md: never commit without instruction): the knowledge base
ai-qa-agents-kb is the one repo where an agent commits, and only through
bin/publish.sh. The workflow repo ai-qa-agents is never committed to by an
agent. The application repo and the knowledge base pass untouched, and so do
read-only git commands anywhere (status, diff, log, show, ...).

Payload (PreToolUse, matcher "Bash")
------------------------------------
  tool_name   "Bash"
  tool_input  {"command": "...", ...}
  cwd         working directory the command will run in

Parsing
-------
The command is lexed with shlex (punctuation_chars=True) so that quoting is
respected, then split on &&, ||, ;, |, & into segments. Each segment is
checked on its own. A leading `cd <path>` rewrites the effective cwd for the
segments that follow, and leading VAR=value assignments are skipped. The
effective repository is the `-C <path>` value if present, else the effective
cwd; its toplevel is resolved with `git rev-parse --show-toplevel` and the
block fires only when that toplevel's basename is exactly "ai-qa-agents".

Fail open: any parse or subprocess error exits 0. Exit 2 happens only on a
confirmed match: a write subcommand in a confirmed ai-qa-agents toplevel.
"""

import json
import os
import shlex
import subprocess
import sys

GUARDED_REPO = "ai-qa-agents"

# git subcommands that write history, the index, or the working tree.
BLOCKED = {
    "commit",
    "push",
    "add",
    "rebase",
    "merge",
    "reset",
    "checkout",
}

# Shell control operators that end a command segment.
SEPARATORS = {"&&", "||", ";", "|", "&", "\n"}

# git options that consume the following token as their value.
GIT_OPTS_WITH_VALUE = {
    "-C",
    "-c",
    "--git-dir",
    "--work-tree",
    "--namespace",
    "--exec-path",
    "--config-env",
}


def lex(command):
    """Token list with shell operators kept as their own tokens."""
    lexer = shlex.shlex(command, posix=True, punctuation_chars=True)
    lexer.whitespace_split = True
    return list(lexer)


def segments(tokens):
    """Split a token list into command segments at shell operators."""
    out = []
    current = []
    for token in tokens:
        if token in SEPARATORS or set(token) <= {"&", "|", ";"} and token:
            if current:
                out.append(current)
            current = []
            continue
        current.append(token)
    if current:
        out.append(current)
    return out


def strip_assignments(segment):
    """Drop leading VAR=value prefixes, e.g. `FOO=1 git commit`."""
    i = 0
    while i < len(segment):
        token = segment[i]
        eq = token.find("=")
        if eq > 0 and token[:eq].replace("_", "a").isalnum():
            i += 1
            continue
        break
    return segment[i:]


def is_git(token):
    return token == "git" or token.endswith("/git")


def git_target(segment):
    """(-C value or None, subcommand or None) for a `git ...` segment."""
    repo = None
    subcommand = None
    i = 1
    while i < len(segment):
        token = segment[i]
        if token in GIT_OPTS_WITH_VALUE:
            value = segment[i + 1] if i + 1 < len(segment) else None
            if token == "-C" and value:
                repo = value
            i += 2
            continue
        if token.startswith("-C") and len(token) > 2:
            repo = token[2:]
            i += 1
            continue
        for opt in ("--git-dir=", "--work-tree="):
            if token.startswith(opt):
                repo = token[len(opt):]
                break
        if token.startswith("-"):
            i += 1
            continue
        subcommand = token
        break
    return repo, subcommand


def toplevel(path):
    """Repository toplevel for `path`, or "" when it is not in a repo."""
    if not path or not os.path.isdir(path):
        return ""
    try:
        result = subprocess.run(
            ["git", "-C", path, "rev-parse", "--show-toplevel"],
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            timeout=5,
        )
    except (OSError, subprocess.SubprocessError):
        return ""
    if result.returncode != 0:
        return ""
    return result.stdout.decode("utf-8", "ignore").strip()


def resolve(path, cwd):
    """Absolute path for a token. "" when it cannot be resolved to a real dir.

    shlex does not expand the shell's variables, so `$CLAUDE_PROJECT_DIR` and
    `$QA_AGENTS_KB_PATH` are expanded here from the hook's own environment:
    Claude Code exports both, and without this a `cd "$CLAUDE_PROJECT_DIR"`
    would slip past the guard.
    """
    path = os.path.expanduser(os.path.expandvars(path))
    if "$" in path:
        return ""  # a variable we cannot resolve: fail open
    if not os.path.isabs(path):
        if not cwd:
            return ""
        path = os.path.join(cwd, path)
    return os.path.realpath(path)


def offence(command, cwd):
    """(subcommand, toplevel) of the first blocked call, or None."""
    try:
        tokens = lex(command)
    except ValueError:
        return None

    effective_cwd = cwd or os.getcwd()
    for segment in segments(tokens):
        segment = strip_assignments(segment)
        if not segment:
            continue

        if segment[0] == "cd" and len(segment) > 1:
            # An unresolvable target leaves the cwd unknown, so later segments
            # fail open rather than being judged against a stale directory.
            effective_cwd = resolve(segment[1], effective_cwd)
            continue

        if not is_git(segment[0]):
            continue

        repo, subcommand = git_target(segment)
        if subcommand not in BLOCKED:
            continue

        target = resolve(repo, effective_cwd) if repo else effective_cwd
        top = toplevel(target)
        if top and os.path.basename(os.path.realpath(top)) == GUARDED_REPO:
            return subcommand, top
    return None


def main():
    try:
        payload = json.load(sys.stdin)
    except Exception:
        return 0
    if not isinstance(payload, dict):
        return 0

    tool_input = payload.get("tool_input")
    if not isinstance(tool_input, dict):
        return 0
    command = tool_input.get("command")
    if not command or not isinstance(command, str):
        return 0

    cwd = payload.get("cwd") or ""
    found = offence(command, cwd if isinstance(cwd, str) else "")
    if not found:
        return 0

    subcommand, top = found
    sys.stderr.write(
        "Blocked: `git %s` in %s. Agents never commit in %s; "
        "the knowledge base is the only repo they write to, via bin/publish.sh.\n"
        % (subcommand, top, GUARDED_REPO)
    )
    return 2


if __name__ == "__main__":
    try:
        code = main()
    except Exception:
        code = 0  # fail open: a broken guard must never block the agent
    sys.exit(code)
