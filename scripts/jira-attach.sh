#!/usr/bin/env bash
# Jira attachment upload helper for the QA workflows.
#
# Reads JIRA_BASE_URL / JIRA_EMAIL / JIRA_API_TOKEN from the environment, falling
# back to ~/.claude.env when the shell was started before those were set.
#
# The method (POST) and the path (/rest/api/3/issue/<KEY>/attachments) are fixed
# here, and the issue key is shape-checked, so a caller cannot redirect the
# request at another endpoint. This is the whole point of the script: the
# permission rule allows `bash scripts/jira-attach.sh`, never bare `curl`, so no
# agent can reach an arbitrary URL.
#
# Credentials go to curl through a config file on stdin, never as command-line
# arguments, so the token does not appear in the transcript or in `ps` output.
#
# Usage:
#   bash scripts/jira-attach.sh PROJ-123 path/to/file.md [more files...]
#
# Output: one line per file, `OK <code> <file>` or `FAIL <code> <file>`.
# Exit:   0 all uploaded, 1 one or more failed, 2 usage or environment problem.
set -uo pipefail

fail_usage() { echo "$*" >&2; exit 2; }

ISSUE_KEY="${1:-}"
shift || true

[ -n "$ISSUE_KEY" ] || fail_usage "usage: bash scripts/jira-attach.sh <ISSUE-KEY> <file> [file...]"
[ "$#" -gt 0 ] || fail_usage "no files given; nothing to upload"

# A Jira key and nothing else. Blocks path traversal or a query string smuggled
# in through the key.
if ! printf '%s' "$ISSUE_KEY" | grep -qE '^[A-Z][A-Z0-9]*-[0-9]+$'; then
  fail_usage "'$ISSUE_KEY' is not a Jira issue key (expected e.g. PROJ-123)"
fi

# Read the one variable we need from
# ~/.claude.env when the environment does not carry it.
env_fallback() {
  local name="$1" line
  [ -n "${!name:-}" ] && return 0
  [ -r "$HOME/.claude.env" ] || return 0
  line="$(grep -m1 -E "^[[:space:]]*(export[[:space:]]+)?${name}=" "$HOME/.claude.env" || true)"
  [ -n "$line" ] || return 0
  line="${line#*"${name}="}"
  line="${line%\"}"; line="${line#\"}"
  line="${line%\'}"; line="${line#\'}"
  printf -v "$name" '%s' "$line"
  export "${name?}"
}

for var in JIRA_BASE_URL JIRA_EMAIL JIRA_API_TOKEN; do
  env_fallback "$var"
  [ -n "${!var:-}" ] || fail_usage "MISSING $var (set it in ~/.claude.env)"
done

case "$JIRA_BASE_URL" in
  https://*) ;;
  *) fail_usage "JIRA_BASE_URL must be https:// (got '${JIRA_BASE_URL%%:*}:...')" ;;
esac

URL="${JIRA_BASE_URL%/}/rest/api/3/issue/${ISSUE_KEY}/attachments"

# Honour TMPDIR explicitly: the agent sandbox denies the system temp directory and
# sets TMPDIR to a writable one, and a bare `mktemp` ignores that.
BODY="$(mktemp "${TMPDIR:-/tmp}/jira-attach.XXXXXX")" \
  || fail_usage "cannot create a temp file in ${TMPDIR:-/tmp}"
trap 'rm -f "$BODY"' EXIT

status=0
for file in "$@"; do
  if [ ! -r "$file" ]; then
    echo "FAIL --- $file (not readable)"
    status=1
    continue
  fi

  # --config - keeps url and credentials off the argument list.
  code="$(curl --silent --show-error --output "$BODY" --write-out '%{http_code}' \
    --request POST \
    --header "X-Atlassian-Token: no-check" \
    --form "file=@${file}" \
    --config - <<CFG || true
url = "${URL}"
user = "${JIRA_EMAIL}:${JIRA_API_TOKEN}"
CFG
  )"

  if [ "$code" = "200" ] || [ "$code" = "201" ]; then
    echo "OK $code $file"
  else
    echo "FAIL ${code:-000} $file"
    # The body can carry a Jira error message; it never contains the token.
    head -c 300 "$BODY" >&2 2>/dev/null || true
    echo >&2
    status=1
  fi
done

exit "$status"
