#!/usr/bin/env bash
# Set `changed:` in the frontmatter of the given command/skill files to today.
# Companion to scripts/check-changed.sh (the pre-commit hook). Meant for the user at commit
# time: it writes via mv into commands/ and .claude/skills/, which the agent sandbox blocks —
# an agent stamps `changed:` with the Edit tool instead.
today=$(date +%Y-%m-%d)
for f in "$@"; do
  awk -v d="$today" '/^---$/{n++} n==1 && /^changed:/{$0="changed: " d} {print}' "$f" > "$f.tmp" && mv "$f.tmp" "$f"
  echo "stamped $f"
done
