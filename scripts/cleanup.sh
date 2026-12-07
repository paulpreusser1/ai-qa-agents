#!/usr/bin/env bash
# Delete .claude/output run folders older than 30 days.
# Run from anywhere in the project — paths resolve relative to this script.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUTPUT_DIR="$REPO_ROOT/.claude/output"

echo "Scanning $OUTPUT_DIR for run folders older than 30 days..."

deleted=0
while IFS= read -r -d '' dir; do
  echo "  Removing: $dir"
  rm -rf "$dir"
  ((deleted++)) || true
done < <(find "$OUTPUT_DIR" -mindepth 2 -maxdepth 2 -type d -mtime +30 -print0)

if [ "$deleted" -eq 0 ]; then
  echo "Nothing to delete."
else
  echo "Removed $deleted folder(s)."
fi
