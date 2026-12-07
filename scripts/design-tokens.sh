#!/usr/bin/env bash
# Build the design-token map the design-review workflow compares against.
#
# Reads the `:root { --name: value; }` block of the CSS/SCSS file named by APP_DESIGN_TOKENS_FILE
# (relative to $APP_SRC_PATH, or absolute) and writes both lookup directions as JSON: token name
# -> value, and value -> token names. One level of `var(--other)` is resolved; colours are
# normalised to lowercase 6-digit hex. Shell + awk + jq on purpose: the permission allow-list can
# name `bash scripts/design-tokens.sh` narrowly.
#
# Usage:  bash scripts/design-tokens.sh <output.json>    (parent directory must exist)
#
# Output (keys sorted, so re-runs diff cleanly):
#   { "source": "<path as configured>", "generated": "<ISO time>",
#     "tokens": { "--accent": "#0066ff", ... },
#     "by_value": { "#0066ff": ["--accent"], ... },
#     "figma_typography": { "<Figma text style>": "<font token>", ... } }
# figma_typography comes from the optional config/figma-typography.tsv (lines
# `<Figma text style name><TAB><font token>`); `{}` when the file is absent.
#
# Exit: 0 + `TOKENS_OK <n>` on success (warning on stderr below 10 tokens); 2 usage error;
#       4 + `TOKENS_ABSENT` when APP_DESIGN_TOKENS_FILE is unset (the command continues without a map);
#       1 for a missing file or output directory, or 0 tokens parsed.
set -euo pipefail

MIN_TOKENS=1
WARN_TOKENS=10
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

usage() {
  echo "usage: bash scripts/design-tokens.sh <output.json>   (reads \$APP_DESIGN_TOKENS_FILE)" >&2
  exit 2
}

fail() {
  echo "design-tokens: $*" >&2
  exit 1
}

[ "$#" -eq 1 ] || usage
OUT="$1"
case "$OUT" in -h|--help) usage ;; esac

if [ -z "${APP_DESIGN_TOKENS_FILE:-}" ]; then
  echo "TOKENS_ABSENT"
  exit 4
fi
SOURCE_REL="$APP_DESIGN_TOKENS_FILE"
case "$SOURCE_REL" in
  /*) SOURCE="$SOURCE_REL" ;;
  *)  [ -n "${APP_SRC_PATH:-}" ] || fail "APP_SRC_PATH is unset; needed for the relative path $SOURCE_REL"
      SOURCE="${APP_SRC_PATH%/}/$SOURCE_REL" ;;
esac
[ -f "$SOURCE" ] || fail "source file not found: $SOURCE"
OUT_DIR="$(dirname "$OUT")"
[ -d "$OUT_DIR" ] || fail "output directory does not exist: $OUT_DIR"
command -v jq >/dev/null 2>&1 || fail "jq is required but not on PATH"

FIGMA_TYPOGRAPHY_TSV=""
[ -f "$REPO_ROOT/config/figma-typography.tsv" ] && FIGMA_TYPOGRAPHY_TSV="$(cat "$REPO_ROOT/config/figma-typography.tsv")"

# Parse the `:root { ... }` block into `name<TAB>value` lines (awk: bash 3.2 has no associative
# arrays). Only :root is read, tracked by brace depth, so nested blocks are skipped. Comments are
# stripped, the block is joined and split on `;` so multi-line values parse as one declaration.
# A token declared twice keeps the last value, as CSS does.
TOKENS_TSV=$(awk '
  function trim(s) { sub(/^[ \t\r\n]+/, "", s); sub(/[ \t\r\n]+$/, "", s); return s }
  function normalise(v) {
    v = trim(v)
    sub(/[ \t]*!default[ \t]*$/, "", v)
    v = trim(v)
    gsub(/[ \t\r\n]+/, " ", v)
    if (v ~ /^#[0-9a-fA-F]{3}$/) {
      v = tolower(v)
      v = "#" substr(v,2,1) substr(v,2,1) substr(v,3,1) substr(v,3,1) substr(v,4,1) substr(v,4,1)
    } else if (v ~ /^#[0-9a-fA-F]{6}$/) {
      v = tolower(v)
    }
    return v
  }
  BEGIN { depth = 0; inroot = 0; buf = "" }
  {
    line = $0
    sub(/[ \t]*\/\/.*$/, "", line)            # `// comment` to end of line
    gsub(/\/\*[^*]*\*\//, "", line)           # single-line `/* comment */`
    if (!inroot) {
      if (line ~ /^[ \t]*:root[ \t]*\{/) { inroot = 1; depth = 1; sub(/^[^{]*\{/, "", line) }
      else next
    }
    # Walk the line character by character so nested blocks inside :root are
    # skipped and the closing brace of :root ends the collection.
    n = length(line)
    for (i = 1; i <= n; i++) {
      c = substr(line, i, 1)
      if (c == "{") { depth++; continue }
      if (c == "}") { depth--; if (depth == 0) { inroot = 0; done = 1; break } ; continue }
      if (depth == 1) buf = buf c
    }
    buf = buf " "
    if (done) exit
  }
  END {
    if (!done) { print "design-tokens: no closed :root block found" > "/dev/stderr"; exit 1 }
    count = split(buf, decls, ";")
    order = 0
    for (d = 1; d <= count; d++) {
      decl = trim(decls[d])
      if (decl == "") continue
      colon = index(decl, ":")
      if (colon == 0) continue
      name = trim(substr(decl, 1, colon - 1))
      if (name !~ /^--[A-Za-z0-9_-]+$/) continue
      value = normalise(substr(decl, colon + 1))
      if (value == "") continue
      if (!(name in val)) { order++; names[order] = name }
      val[name] = value
    }
    for (o = 1; o <= order; o++) {
      name = names[o]; v = val[name]
      # One level of var() resolution; unknown references are left as written.
      while (match(v, /var\(--[A-Za-z0-9_-]+\)/)) {
        ref = substr(v, RSTART + 4, RLENGTH - 5)
        if (!(ref in val)) break
        v = substr(v, 1, RSTART - 1) val[ref] substr(v, RSTART + RLENGTH)
      }
      print name "\t" normalise(v)
    }
  }
' "$SOURCE")

COUNT=$(printf '%s\n' "$TOKENS_TSV" | grep -c . || true)
[ "$COUNT" -ge "$MIN_TOKENS" ] || fail "no tokens parsed from $SOURCE (is there a :root { --name: value; } block?)"
[ "$COUNT" -ge "$WARN_TOKENS" ] || echo "design-tokens: warning: only $COUNT tokens parsed from $SOURCE" >&2

# %z gives +0200; ISO-8601 wants +02:00, so insert the colon.
GENERATED=$(date +%Y-%m-%dT%H:%M:%S%z | sed -E 's/([+-][0-9]{2})([0-9]{2})$/\1:\2/')

# Assemble in jq: -S sorts keys and by_value lists are
# sorted explicitly, so the output is stable across runs.
jq -S -n \
  --arg source "$SOURCE_REL" \
  --arg generated "$GENERATED" \
  --rawfile tokens_tsv /dev/stdin \
  --arg typography_tsv "$FIGMA_TYPOGRAPHY_TSV" '
  def tsv_to_object:
    split("\n") | map(select(length > 0) | split("\t") | {key: .[0], value: .[1]}) | from_entries;
  ($tokens_tsv | tsv_to_object) as $tokens
  | {
      source: $source,
      generated: $generated,
      tokens: $tokens,
      by_value: ($tokens | to_entries | group_by(.value)
                 | map({key: .[0].value, value: (map(.key) | sort)}) | from_entries),
      figma_typography: ($typography_tsv | tsv_to_object)
    }
' <<< "$TOKENS_TSV" > "$OUT"

echo "TOKENS_OK $COUNT"
