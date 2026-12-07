#!/usr/bin/env bash
# Field helpers for knowledge-base rows and facts, used by capture-learnings.
#
# Every job here could be done with a one-line `python3 -c` or a shell redirect,
# and that is exactly why the script exists. A `Bash(python3:*)` allow rule is
# arbitrary code execution, and it is also a hole in the canon guard: the guard
# hooks the file tools only, so `python3 -c "open('.claude/rules/x.md','w')"`
# walks straight past it. The same goes for `>>` and `tee -a` aimed at the
# knowledge base's row files: a broad redirect allow could rewrite them, and
# publish.sh then refuses the whole run. Naming `bash scripts/kb-fields.sh` in
# the allow-list gives the workflows one narrow, auditable entry point instead
# of an interpreter or a redirect.
#
# Usage:
#   bash scripts/kb-fields.sh uuid                      # a row uuid
#   bash scripts/kb-fields.sh ts                        # ISO-8601 with timezone
#   bash scripts/kb-fields.sh index-len "<id>" "<line>" # the ≤100 char check
#   bash scripts/kb-fields.sh ledger-append <file|->    # append rows to the KB
#
# Exit: 0 on success. 2 on a usage error. `index-len` exits 1 when the rendered
#       line is over the cap, so a caller can branch on the status as well as
#       read the printed verdict. `ledger-append` exits 1 when the knowledge
#       base is missing or any row fails validation; nothing is appended then.
set -euo pipefail

INDEX_LINE_CAP=100

# SCHEMA.md §2 Row schemas. The enums are hard-coded here rather than read from the KB so a
# row is judged against the schema the script was written for, not against
# whatever file happens to sit at $QA_AGENTS_KB_PATH.
LEDGER_ACTIONS='["add","park","drop","merge","recurrence","flag","none"]'
LIFECYCLE_EVENTS='["archive","unarchive","promote","demote","supersede","confirm","stale","refile","reverify"]'
LIFECYCLE_BY='["audit","maintain","human","migration"]'

usage() {
  cat >&2 <<'EOF'
usage: bash scripts/kb-fields.sh <command> [args]

  uuid                        print a random uuid4
  ts                          print an ISO-8601 timestamp with timezone offset
  index-len "<id>" "<line>"   print `<n> OK|TOO LONG` for "<id> | <line>"
  ledger-append <file|->      validate JSONL rows (a file, or stdin with `-`)
                              and append them to $QA_AGENTS_KB_PATH:
                              rows with "action" -> ledger.jsonl,
                              rows with "event"  -> lifecycle.jsonl.
                              All rows are checked first; one bad row and
                              nothing is written.
EOF
  exit 2
}

# ledger-append helpers -------------------------------------------------------

la_fail() { echo "ledger-append: $*" >&2; exit 1; }

# Resolve and check the knowledge base. Only $QA_AGENTS_KB_PATH is accepted:
# this subcommand inherits a broad Bash allow, so it must never be steerable to
# another directory through a fallback or an argument.
la_resolve_kb() {
  [ -n "${QA_AGENTS_KB_PATH:-}" ] || la_fail "QA_AGENTS_KB_PATH is not set; refusing to guess a destination"
  [ -d "$QA_AGENTS_KB_PATH" ] || la_fail "QA_AGENTS_KB_PATH='$QA_AGENTS_KB_PATH' is not a directory"
  [ -f "$QA_AGENTS_KB_PATH/index/ROUTER.md" ] || la_fail "no index/ROUTER.md under '$QA_AGENTS_KB_PATH'; not a knowledge base (KB_ABSENT)"
  for f in ledger.jsonl lifecycle.jsonl; do
    # publish.sh only stages a modified row file that already exists at HEAD;
    # creating one here would produce a commit it refuses
    [ -f "$QA_AGENTS_KB_PATH/$f" ] || la_fail "'$QA_AGENTS_KB_PATH/$f' does not exist; refusing to create it"
  done
  command -v jq >/dev/null 2>&1 || la_fail "jq is required to validate rows"
}

# Validate one line. Prints `OK ledger`, `OK lifecycle`, or `ERR <reasons>`.
# Slurping the line (-s) catches a line that holds two JSON values, which a
# plain `jq -e .` would accept.
la_validate_line() {
  printf '%s\n' "$1" | jq -r -s \
    --argjson actions "$LEDGER_ACTIONS" \
    --argjson events "$LIFECYCLE_EVENTS" \
    --argjson by "$LIFECYCLE_BY" '
    def need($k): if has($k) then empty else "missing field \"\($k)\"" end;
    def nonempty($k):
      if (.[$k] | type) == "string" and (.[$k] | length) > 0 then empty
      else "field \"\($k)\" must be a non-empty string" end;
    def in_enum($k; $set):
      if (.[$k] | type) == "string" and IN(.[$k]; $set[]) then empty
      else "field \"\($k)\" is \(.[$k] | tojson), expected one of \($set | join("|"))" end;
    if length != 1 then "ERR line must hold exactly one JSON value"
    elif (.[0] | type) != "object" then "ERR line is not a JSON object"
    else .[0] as $r
      | ($r | has("action")) as $is_ledger
      | ($r | has("event")) as $is_lifecycle
      | if $is_ledger and $is_lifecycle then "ERR row has both \"action\" and \"event\"; a row is a ledger row or a lifecycle row, not both"
        elif ($is_ledger or $is_lifecycle | not) then "ERR row has neither \"action\" nor \"event\""
        else
          ( [ ($r | nonempty("uuid")), ($r | nonempty("ts")),
              ($r | nonempty("run_id")), ($r | nonempty("author")) ]
            + ( if $is_ledger then
                  [ ($r | in_enum("action"; $actions)),
                    ($r | need("target")), ($r | need("entry")), ($r | need("category")),
                    ($r | need("source")), ($r | need("skill")),
                    ( if ($r.dedupe_checked | type) == "array" then empty
                      else "field \"dedupe_checked\" must be an array" end ) ]
                else
                  [ ($r | in_enum("event"; $events)),
                    ($r | nonempty("fact")),
                    ($r | in_enum("by"; $by)),
                    ($r | need("evidence")) ]
                end ) )
          | if length == 0 then (if $is_ledger then "OK ledger" else "OK lifecycle" end)
            else "ERR " + join("; ") end
        end
    end' 2>/dev/null || echo "ERR not valid JSON"
}

la_uuid_of() { printf '%s\n' "$1" | jq -r '.uuid'; }

# Append only. publish.sh accepts a modified row file only when HEAD's blob is
# a byte-prefix of the working copy, so the existing bytes are never touched.
# A file whose last byte is not a newline gets one first, otherwise the first
# new row would be glued onto the previous one. `$(tail -c 1)` is empty exactly
# when that byte is a newline, because command substitution strips it.
la_append_rows() {
  local dest="$1"; shift
  [ "$#" -gt 0 ] || return 0
  if [ -s "$dest" ] && [ -n "$(tail -c 1 -- "$dest")" ]; then
    printf '\n' >> "$dest"
  fi
  printf '%s\n' "$@" >> "$dest"
}

# Existing uuids of a row file, one per line. Rows lint checks for uniqueness
# within a file, so a repeat would make publish.sh fail after the append.
la_existing_uuids() { jq -r 'select(type == "object") | .uuid // empty' "$1" 2>/dev/null || true; }

ledger_append() {
  [ "$#" -eq 1 ] || usage
  local src="$1"
  la_resolve_kb
  local kb="$QA_AGENTS_KB_PATH"

  if [ "$src" != "-" ]; then
    [ -f "$src" ] || la_fail "input '$src' is not a file"
  fi

  local -a ledger_rows=() lifecycle_rows=()
  local -a errors=()
  local line verdict lineno=0 kind uuid seen=" "
  local ledger_seen lifecycle_seen
  ledger_seen="$(la_existing_uuids "$kb/ledger.jsonl")"
  lifecycle_seen="$(la_existing_uuids "$kb/lifecycle.jsonl")"

  # `|| [ -n "$line" ]` keeps a final line that has no trailing newline
  while IFS= read -r line || [ -n "$line" ]; do
    lineno=$((lineno + 1))
    case "$line" in *[![:space:]]*) ;; *) continue ;; esac   # blank line

    verdict="$(la_validate_line "$line")"
    case "$verdict" in
      "OK ledger")    kind=ledger ;;
      "OK lifecycle") kind=lifecycle ;;
      *) errors+=("line $lineno: ${verdict#ERR }"); continue ;;
    esac

    uuid="$(la_uuid_of "$line")"
    case "$seen" in *" $uuid "*)
      errors+=("line $lineno: uuid $uuid appears twice in the input"); continue ;;
    esac
    seen="$seen$uuid "

    if [ "$kind" = ledger ]; then
      if printf '%s\n' "$ledger_seen" | grep -qxF -- "$uuid"; then
        errors+=("line $lineno: uuid $uuid already exists in ledger.jsonl"); continue
      fi
      ledger_rows+=("$line")
    else
      if printf '%s\n' "$lifecycle_seen" | grep -qxF -- "$uuid"; then
        errors+=("line $lineno: uuid $uuid already exists in lifecycle.jsonl"); continue
      fi
      lifecycle_rows+=("$line")
    fi
  done < <(if [ "$src" = "-" ]; then cat; else cat -- "$src"; fi)

  if [ "${#errors[@]}" -gt 0 ]; then
    echo "ledger-append: refused, nothing appended (${#errors[@]} bad row(s)):" >&2
    printf '  %s\n' "${errors[@]}" >&2
    exit 1
  fi

  la_append_rows "$kb/ledger.jsonl" "${ledger_rows[@]+"${ledger_rows[@]}"}"
  la_append_rows "$kb/lifecycle.jsonl" "${lifecycle_rows[@]+"${lifecycle_rows[@]}"}"

  echo "appended ${#ledger_rows[@]} ledger, ${#lifecycle_rows[@]} lifecycle"
}

# -----------------------------------------------------------------------------

case "${1:-}" in
  uuid)
    [ "$#" -eq 1 ] || usage
    # uuidgen ships with macOS and util-linux; lowercase to match the row format.
    uuidgen | tr '[:upper:]' '[:lower:]'
    ;;

  ts)
    [ "$#" -eq 1 ] || usage
    # %z gives +0200; the schema wants +02:00, so insert the colon.
    date +%Y-%m-%dT%H:%M:%S%z | sed -E 's/([+-][0-9]{2})([0-9]{2})$/\1:\2/'
    ;;

  index-len)
    [ "$#" -eq 3 ] || usage
    rendered="$2 | $3"
    n="${#rendered}"
    if [ "$n" -le "$INDEX_LINE_CAP" ]; then
      echo "$n OK"
    else
      echo "$n TOO LONG"
      exit 1
    fi
    ;;

  ledger-append)
    shift
    ledger_append "$@"
    ;;

  *)
    usage
    ;;
esac
