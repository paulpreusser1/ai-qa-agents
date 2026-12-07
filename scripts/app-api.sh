#!/usr/bin/env bash
# App API helper for seeding test data in the QA workflows.
#
# Reads APP_API_URL (and optionally APP_API_TOKEN / APP_API_AUTH_HEADER) from the
# environment, falling back to ~/.claude.env when the shell was started before
# those were set.
#
# The request always goes to "$APP_API_URL<path>"; the path must start with "/" and
# may not contain "..", a scheme or whitespace, so a caller cannot redirect the
# request at another host. Agents use this script, never bare `curl`.
#
# Permissions: only GET and POST are pre-approved in `.claude/settings.json`. PUT,
# PATCH and DELETE work, but Claude Code asks first. To let agents run them without a
# prompt, add e.g. "Bash(bash scripts/app-api.sh PUT:*)" / PATCH / DELETE to the allow
# list, only if you want agents to change or delete data in your app without asking.
# Write the method in upper case so the rules match.
#
# The token goes to curl through a config on stdin, never as a command-line
# argument, so it does not appear in the transcript or in `ps` output. The header
# name defaults to "Authorization: Bearer"; set APP_API_AUTH_HEADER to change it
# (for example "X-Api-Key:" for a bare key header). No token set: no auth header.
#
# Usage:
#   bash scripts/app-api.sh <METHOD> <path> [json-file]
#
# Output: the response body on stdout.
# Exit:   0 HTTP < 400, 1 HTTP >= 400 or transport error (status on stderr),
#         2 usage or environment problem.
set -uo pipefail

fail_usage() { echo "$*" >&2; exit 2; }

METHOD="${1:-}"
API_PATH="${2:-}"
BODY_FILE="${3:-}"

[ -n "$METHOD" ] && [ -n "$API_PATH" ] \
  || fail_usage "usage: bash scripts/app-api.sh <METHOD> <path> [json-file]"

METHOD="$(printf '%s' "$METHOD" | tr '[:lower:]' '[:upper:]')"
case "$METHOD" in
  GET|POST|PUT|PATCH|DELETE) ;;
  *) fail_usage "unsupported method '$METHOD' (GET, POST, PUT, PATCH, DELETE)" ;;
esac

case "$API_PATH" in
  /*) ;;
  *) fail_usage "path must start with / (got '$API_PATH')" ;;
esac
if printf '%s' "$API_PATH" | grep -qE '\.\.|://|[[:space:]"\\]'; then
  fail_usage "path '$API_PATH' contains '..', a scheme, whitespace or a quote"
fi

if [ -n "$BODY_FILE" ] && [ ! -r "$BODY_FILE" ]; then
  fail_usage "json file not readable: $BODY_FILE"
fi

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

env_fallback APP_API_URL
env_fallback APP_API_TOKEN
env_fallback APP_API_AUTH_HEADER

[ -n "${APP_API_URL:-}" ] \
  || fail_usage "APP_API_URL is not set (profile file profiles/<profile>.env); the app has no API route for seeding"

case "$APP_API_URL" in
  http://*|https://*) ;;
  *) fail_usage "APP_API_URL must start with http:// or https://" ;;
esac

URL="${APP_API_URL%/}${API_PATH}"

# Header line for curl's config file. Reject characters that could break out of
# the quoted config value.
AUTH_LINE=""
if [ -n "${APP_API_TOKEN:-}" ]; then
  HEADER="${APP_API_AUTH_HEADER:-Authorization: Bearer}"
  VALUE="${HEADER} ${APP_API_TOKEN}"
  if printf '%s' "$VALUE" | grep -qE '["\\]|[[:cntrl:]]'; then
    fail_usage "token or header contains a quote, backslash or control character"
  fi
  AUTH_LINE="header = \"${VALUE}\""
fi

BODY="$(mktemp "${TMPDIR:-/tmp}/app-api.XXXXXX")" \
  || fail_usage "cannot create a temp file in ${TMPDIR:-/tmp}"
trap 'rm -f "$BODY"' EXIT

args=(--silent --show-error --output "$BODY" --write-out '%{http_code}' --request "$METHOD")
if [ -n "$BODY_FILE" ]; then
  args+=(--header "Content-Type: application/json" --data-binary "@${BODY_FILE}")
fi

# --config - keeps url and token off the argument list.
code="$(curl "${args[@]}" --config - <<CFG || true
url = "${URL}"
${AUTH_LINE}
CFG
)"

cat "$BODY"
case "$code" in
  [0-9][0-9][0-9]) ;;
  *) code="000" ;;
esac
if [ "$code" = "000" ] || [ "$code" -ge 400 ]; then
  echo "HTTP $code $METHOD $API_PATH" >&2
  exit 1
fi
exit 0
