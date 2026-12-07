#!/usr/bin/env python3
"""
InstructionsLoaded hook: records which instruction files enter context.

Reads the hook payload on stdin, appends one JSON line to the log, exits 0.
Never blocks, never fails loudly: Claude Code ignores this hook's exit code
and output, so the only job here is to be fast and to never lose a line.

Log:  ~/.claude/knowledge/instructions-loaded.jsonl
      (override with KNOWLEDGE_LOG_DIR)

Each line:
  ts            ISO 8601, local time
  session       session id
  repo          basename of cwd, for filtering one project out of many
  cwd           full working directory
  path          the instruction file that loaded
  name          its basename, e.g. "testing.md"
  scoped        true if it has a paths: field (loads on demand)
  reason        session_start | nested_traversal | path_glob_match
                | include | compact
  lines         line count of the file
  bytes         size of the file
  sidecar       true if the file is a per-skill sidecar rule
  entries       count of top-level "- " bullets in the body
  memory_type   Project | User | ... as reported by the payload
  transcript    transcript file for this agent; differs for a subagent,
                which is currently the only available way to tell one apart
  agent         best-effort main-agent / subagent discriminator, or null

`scoped` plus `bytes` is the cost side of the measurement: an unscoped
rule is carried by every session whether it is relevant or not.

`sidecar` plus `entries` is the cap side: a sidecar is capped at 15 entries,
and any sidecar that never appears here at all is dead weight.

Raw capture
-----------
The hook payload's full field set is undocumented. Set KNOWLEDGE_LOG_RAW=1
and every payload is appended verbatim to raw-payloads.jsonl alongside the
main log. Use it to discover what the payload actually offers, in
particular whether it can distinguish a subagent from the main agent.
"""

import json
import os
import sys
from datetime import datetime

# Payload keys that might carry the instruction file's path: `file_path`, with
# `instructions_path` as a fallback.
PATH_KEYS = ("file_path", "instructions_path")

# Payload keys that might carry a main-agent / subagent discriminator.
# None of these are documented, so `transcript` is the practical fallback.
AGENT_KEYS = (
    "agent_type",
    "subagent_type",
    "agent_name",
    "agent",
    "agent_id",
)

SIDECAR_MARKER = os.path.join(".claude", "rules", "skills") + os.sep


def log_dir() -> str:
    d = os.environ.get("KNOWLEDGE_LOG_DIR")
    if not d:
        d = os.path.join(os.path.expanduser("~"), ".claude", "knowledge")
    return d


def measure(path: str) -> tuple:
    """Return (lines, bytes, scoped, entries). Single pass over the file."""
    try:
        size = os.path.getsize(path)
    except OSError:
        return None, None, None, None

    lines = 0
    scoped = False
    entries = 0
    try:
        with open(path, "r", errors="ignore") as fh:
            first = fh.readline()
            if not first:
                return 0, size, False, 0
            lines = 1
            if first.strip() == "---":
                for line in fh:
                    lines += 1
                    if line.strip() == "---":
                        break
                    if line.startswith("paths:"):
                        scoped = True
            else:
                # No frontmatter: the first line is already body.
                if first.startswith("- "):
                    entries += 1
            for line in fh:
                lines += 1
                if line.startswith("- "):
                    entries += 1
    except OSError:
        return None, size, None, None

    return lines, size, scoped, entries


def path_of(payload: dict) -> str:
    for key in PATH_KEYS:
        value = payload.get(key)
        if value:
            return str(value)
    return ""


def agent_of(payload: dict):
    """Best-effort main-agent vs subagent discriminator. None if unavailable."""
    for key in AGENT_KEYS:
        value = payload.get(key)
        if value:
            return value
    return None


def write_raw(directory: str, payload: dict) -> None:
    if os.environ.get("KNOWLEDGE_LOG_RAW") != "1":
        return
    try:
        os.makedirs(directory, exist_ok=True)
        with open(os.path.join(directory, "raw-payloads.jsonl"), "a") as fh:
            fh.write(json.dumps(payload, default=str) + "\n")
    except (OSError, TypeError, ValueError):
        pass


def main() -> None:
    try:
        payload = json.load(sys.stdin)
    except Exception:
        return

    if not isinstance(payload, dict):
        return

    directory = log_dir()

    # Raw capture happens before the path check: a payload with no
    # instructions_path is exactly the kind we want to learn about.
    write_raw(directory, payload)

    path = path_of(payload)
    if not path:
        return

    cwd = payload.get("cwd") or ""
    lines, size, scoped, entries = measure(path)

    record = {
        "ts": datetime.now().astimezone().isoformat(timespec="seconds"),
        "session": payload.get("session_id"),
        "repo": os.path.basename(cwd.rstrip("/")) or None,
        "cwd": cwd or None,
        "path": path or None,
        "name": os.path.basename(path) or None,
        "scoped": scoped,
        "reason": payload.get("load_reason"),
        "lines": lines,
        "bytes": size,
        "sidecar": SIDECAR_MARKER in path,
        "entries": entries,
        "memory_type": payload.get("memory_type"),
        "transcript": payload.get("transcript_path"),
        "agent": agent_of(payload),
    }

    try:
        os.makedirs(directory, exist_ok=True)
        with open(os.path.join(directory, "instructions-loaded.jsonl"), "a") as fh:
            fh.write(json.dumps(record) + "\n")
    except OSError:
        pass


if __name__ == "__main__":
    try:
        main()
    except Exception:
        pass
    sys.exit(0)
