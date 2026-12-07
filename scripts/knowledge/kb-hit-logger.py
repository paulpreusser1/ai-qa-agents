#!/usr/bin/env python3
"""
PostToolUse(Read) hook: records which knowledge the agents actually read.

Reads the hook payload on stdin, appends one JSON line to the knowledge-base
stats log, exits 0. Never blocks, never fails loudly, never writes outside the
knowledge base.

Payload (PostToolUse, matcher "Read")
-------------------------------------
  tool_name        "Read"
  tool_input       {"file_path": "/abs/path/to/file", ...}
  cwd              working directory of the agent
  session_id       session id
  transcript_path  transcript file. Subagent transcripts live on disk at
                   <project>/<session-id>/subagents/agent-<id>.jsonl, but the
                   payload has been observed carrying the parent session's
                   path for reads made inside subagents. `agent` is therefore
                   "sub" only on positive proof and "unknown" otherwise,
                   never an asserted "main". The row carries a diagnostic
                   `transcript` basename (and `agent_id` / `agent_type` when
                   the payload has them).

Classification
--------------
  under $QA_AGENTS_KB_PATH/facts/   -> event "hit",   key "fact"
  under $QA_AGENTS_KB_PATH/index/   -> event "shard", key "shard"
  under any .claude/rules/          -> event "canon", key "canon_id"
Anything else is ignored.

Canon lives in the *project* repo (ai-qa-agents), not in the knowledge base;
its id is the `id:` value from the file's YAML frontmatter when present, else
the filename stem. Facts and shards are keyed by filename stem.

Row schema (stats/<author>.jsonl in the knowledge base)
--------------------------------------------
  {"uuid","ts","run_id","author","event","fact"|"shard"|"canon_id",
   "agent":"main|sub|unknown","tool":"Read|hook",
   "transcript":"<basename of transcript_path>"}       # diagnostic

Paths
-----------------
  QA_AGENTS_KB_PATH, default "$CLAUDE_PROJECT_DIR/../ai-qa-agents-kb".
  The knowledge base is only written when `git rev-parse --show-toplevel`
  resolves there to a toplevel whose basename is exactly "ai-qa-agents-kb".
  If the directory does not exist, the hook exits 0 in silence (the normal
  state before the knowledge base is cloned).

  run_id comes from $QA_AGENTS_KB_PATH/.current-run (written by sync.sh at
  the start of a run and cleared by publish.sh at its end), else "unknown".
  A read before sync.sh is stamped "unknown", never a previous run's id.
  author is the local part of `git config user.email`.
"""

import json
import os
import subprocess
import sys
import uuid
from datetime import datetime

KB_BASENAME = "ai-qa-agents-kb"
RULES_MARKER = os.path.join(".claude", "rules") + os.sep


def run_git(args, cwd=None):
    """Return stripped stdout of a git command, or "" on any failure."""
    try:
        out = subprocess.run(
            ["git"] + list(args),
            cwd=cwd or None,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            timeout=5,
        )
    except (OSError, subprocess.SubprocessError):
        return ""
    if out.returncode != 0:
        return ""
    try:
        return out.stdout.decode("utf-8", "ignore").strip()
    except Exception:
        return ""


def project_dir(payload):
    return (
        os.environ.get("CLAUDE_PROJECT_DIR")
        or payload.get("cwd")
        or os.getcwd()
    )


def kb_path(payload):
    """Configured knowledge-base path, unvalidated. "" if not derivable."""
    configured = os.environ.get("QA_AGENTS_KB_PATH")
    if configured:
        return os.path.abspath(os.path.expanduser(configured))
    base = project_dir(payload)
    if not base:
        return ""
    return os.path.abspath(os.path.join(base, os.pardir, KB_BASENAME))


def kb_toplevel(path):
    """Validated KB toplevel, or "": refuse anything not named ai-qa-agents-kb."""
    if not path or not os.path.isdir(path):
        return ""
    top = run_git(["-C", path, "rev-parse", "--show-toplevel"])
    if not top:
        return ""
    top = os.path.realpath(top)
    if os.path.basename(top) != KB_BASENAME:
        return ""
    return top


def under(path, root):
    """True if `path` is inside directory `root`."""
    if not root:
        return False
    root = os.path.realpath(root).rstrip(os.sep) + os.sep
    return path.startswith(root)


def frontmatter_id(path):
    """`id:` from a file's YAML frontmatter, or "" if absent/unreadable."""
    try:
        with open(path, "r", errors="ignore") as fh:
            if fh.readline().strip() != "---":
                return ""
            for line in fh:
                stripped = line.strip()
                if stripped == "---":
                    return ""
                if stripped.startswith("id:"):
                    return stripped[3:].strip().strip("\"'")
    except OSError:
        return ""
    return ""


def author_of(payload):
    email = run_git(["config", "user.email"], cwd=project_dir(payload))
    if not email:
        email = run_git(["config", "user.email"])
    if not email or "@" not in email:
        return email.strip().lower() or "unknown"
    return email.split("@", 1)[0].strip().lower() or "unknown"


def run_id_of(top):
    marker = os.path.join(top, ".current-run")
    try:
        with open(marker, "r", errors="ignore") as fh:
            value = fh.readline().strip()
    except OSError:
        return "unknown"
    return value or "unknown"


def agent_of(payload):
    """sub | unknown. Never "main": nothing in the payload proves it.

    Positive proof of a subagent is a transcript path with a /subagents/
    segment, or an `agent_id` / `agent_type` key in the payload. Anything
    else is "unknown"; a plausible wrong label is worse than an honest gap.
    """
    transcript = payload.get("transcript_path") or ""
    if isinstance(transcript, str) and transcript:
        if "/subagents/" in transcript or os.sep + "subagents" + os.sep in transcript:
            return "sub"
    if payload.get("agent_id") or payload.get("agent_type"):
        return "sub"
    return "unknown"


def diagnostics_of(payload):
    """Fields that let a later reader work out what the payload carried.

    Only the basename of the transcript path (never the full path), plus the
    two agent keys when present.
    """
    out = {}
    transcript = payload.get("transcript_path") or ""
    if isinstance(transcript, str) and transcript:
        out["transcript"] = os.path.basename(transcript)
    for key in ("agent_id", "agent_type"):
        value = payload.get(key)
        if isinstance(value, str) and value:
            out[key] = value
    return out


def classify(path, top):
    """(event, key, value) for a read path, or None if it is not knowledge."""
    stem = os.path.splitext(os.path.basename(path))[0]
    if not stem:
        return None
    if under(path, os.path.join(top, "facts")):
        return "hit", "fact", stem
    if under(path, os.path.join(top, "index")):
        return "shard", "shard", stem
    if RULES_MARKER in path:
        return "canon", "canon_id", frontmatter_id(path) or stem
    return None


def main():
    try:
        payload = json.load(sys.stdin)
    except Exception:
        return
    if not isinstance(payload, dict):
        return

    tool_input = payload.get("tool_input")
    if not isinstance(tool_input, dict):
        return
    file_path = tool_input.get("file_path")
    if not file_path or not isinstance(file_path, str):
        return
    path = os.path.realpath(os.path.expanduser(file_path))

    # Cheap reject before any subprocess: a Read that can never be knowledge.
    configured = kb_path(payload)
    if RULES_MARKER not in path and not under(path, configured):
        return

    top = kb_toplevel(configured)
    if not top:
        # No knowledge base on this machine yet (or it is not ai-qa-agents-kb).
        return

    classified = classify(path, top)
    if classified is None:
        return
    event, key, value = classified

    tool_name = payload.get("tool_name")
    record = {
        "uuid": str(uuid.uuid4()),
        "ts": datetime.now().astimezone().isoformat(timespec="seconds"),
        "run_id": run_id_of(top),
        "author": author_of(payload),
        "event": event,
        key: value,
        "agent": agent_of(payload),
        "tool": "Read" if tool_name == "Read" else "hook",
    }
    record.update(diagnostics_of(payload))

    stats_dir = os.path.join(top, "stats")
    try:
        os.makedirs(stats_dir, exist_ok=True)
        target = os.path.join(stats_dir, record["author"] + ".jsonl")
        with open(target, "a") as fh:
            fh.write(json.dumps(record) + "\n")
    except (OSError, TypeError, ValueError):
        pass


if __name__ == "__main__":
    try:
        main()
    except Exception:
        pass
    sys.exit(0)
