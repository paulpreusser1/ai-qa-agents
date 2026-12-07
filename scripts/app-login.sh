#!/usr/bin/env bash
# Log in to the app and write a Playwright storage-state file (the one .mcp.json loads).
#
# Usage:
#   bash scripts/app-login.sh                      # profile $APP_PROFILE, else default
#   APP_PROFILE=<name> bash scripts/app-login.sh   # another profile
#
# Settings come from the environment, else from profiles/<profile>.env (so it also works by
# hand in a terminal). Credentials: profile default -> environment, else ~/.claude.env;
# other profiles -> ~/.claude.env.<profile> wins. Secrets are never printed and never on argv.
#
# APP_LOGIN_MODE:
#   form    optional CSRF GET, then POST to APP_LOGIN_URL (default APP_BASE_URL); exit 2 on failure
#   manual  exit 3 with the codegen command the user runs once
#   none    nothing to do
# Output: $APP_STORAGE_STATE, else .claude/.auth/app-storage.<profile>.json
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
AUTH_DIR="$REPO_ROOT/.claude/.auth"
PROFILE="${APP_PROFILE:-default}"
STORAGE_PATH="${APP_STORAGE_STATE:-$AUTH_DIR/app-storage.$PROFILE.json}"

# Print the value of KEY from a KEY=VALUE / export KEY=VALUE file (quotes stripped), no sourcing.
file_value() {
  { grep -E "^(export +)?$2=" "$1" 2>/dev/null || true; } | tail -n1 | cut -d= -f2- \
    | sed -e 's/^"//' -e 's/"$//' -e "s/^'//" -e "s/'$//"
}

# Fill APP_* settings that the environment lacks from the profile file.
PROFILE_FILE="$REPO_ROOT/profiles/$PROFILE.env"
if [ -f "$PROFILE_FILE" ]; then
  for k in APP_BASE_URL APP_LOGIN_MODE APP_LOGIN_URL APP_LOGIN_USER_FIELD APP_LOGIN_PASS_FIELD \
           APP_LOGIN_CSRF_FIELD APP_LOGIN_EXTRA_FIELDS; do
    [ -n "${!k:-}" ] || { v="$(file_value "$PROFILE_FILE" "$k")"; [ -z "$v" ] || export "$k=$v"; }
  done
fi

MODE="${APP_LOGIN_MODE:-form}"
case "$MODE" in
  none) echo "login not required"; exit 0 ;;
  manual)
    echo "Manual login: run once, log in in the browser, close it:" >&2
    echo "npx playwright codegen --save-storage=.claude/.auth/app-storage.$PROFILE.json ${APP_BASE_URL:-<APP_BASE_URL>}" >&2
    exit 3 ;;
  form) ;;
  *) echo "ERROR: APP_LOGIN_MODE must be form, manual or none (got '$MODE')" >&2; exit 1 ;;
esac

[ -n "${APP_BASE_URL:-}" ] || { echo "ERROR: APP_BASE_URL is not set (profiles/$PROFILE.env)" >&2; exit 1; }

if [ "$PROFILE" = "default" ]; then
  CRED_FILE="$HOME/.claude.env"
  user="${APP_USERNAME:-$(file_value "$CRED_FILE" APP_USERNAME)}"
  pass="${APP_PASSWORD:-$(file_value "$CRED_FILE" APP_PASSWORD)}"
else
  CRED_FILE="$HOME/.claude.env.$PROFILE"
  user="$(file_value "$CRED_FILE" APP_USERNAME)"; user="${user:-${APP_USERNAME:-}}"
  pass="$(file_value "$CRED_FILE" APP_PASSWORD)"; pass="${pass:-${APP_PASSWORD:-}}"
fi
[ -n "$user" ] && [ -n "$pass" ] || { echo "ERROR: APP_USERNAME / APP_PASSWORD not found in environment or $CRED_FILE" >&2; exit 1; }

LOGIN_URL="${APP_LOGIN_URL:-$APP_BASE_URL}"
mkdir -p "$AUTH_DIR" "$(dirname "$STORAGE_PATH")"
JAR="$AUTH_DIR/.cookies.tmp"
trap 'rm -f "$JAR"' EXIT

# Optional CSRF step: GET the form, copy the hidden input's value.
csrf_args=()
if [ -n "${APP_LOGIN_CSRF_FIELD:-}" ]; then
  page="$(curl -s -c "$JAR" -L "$LOGIN_URL" || true)"
  token="$(printf '%s' "$page" | tr '\n' ' ' \
    | grep -oE "<input[^>]*name=[\"']${APP_LOGIN_CSRF_FIELD}[\"'][^>]*>" | head -n1 \
    | sed -E "s/.*value=[\"']([^\"']*)[\"'].*/\1/" || true)"
  [ -n "$token" ] && csrf_args=(--data-urlencode "${APP_LOGIN_CSRF_FIELD}=${token}")
fi

extra_args=()
[ -n "${APP_LOGIN_EXTRA_FIELDS:-}" ] && extra_args=(--data "$APP_LOGIN_EXTRA_FIELDS")

# Credentials are passed through a curl config on stdin, so they never reach argv.
esc() { printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g'; }
http_code=$(curl -s -o /dev/null -w "%{http_code}" -b "$JAR" -c "$JAR" -L \
  ${csrf_args[@]+"${csrf_args[@]}"} ${extra_args[@]+"${extra_args[@]}"} \
  --config - <<CFG || true
url = "$(esc "$LOGIN_URL")"
data-urlencode = "$(esc "${APP_LOGIN_USER_FIELD:-username}=$user")"
data-urlencode = "$(esc "${APP_LOGIN_PASS_FIELD:-password}=$pass")"
CFG
)

# Netscape cookie jar -> Playwright storageState. Columns: domain flag path secure expiry name value.
# HttpOnly cookies carry a "#HttpOnly_" prefix on the domain.
cookie_json=$(awk -F'\t' '
  BEGIN { first = 1; printf "[" }
  NF >= 7 {
    dom = $1; httpOnly = "false";
    if (index(dom, "#HttpOnly_") == 1) { dom = substr(dom, 11); httpOnly = "true" }
    secure = ($4 == "TRUE") ? "true" : "false";
    expires = ($5 == 0 ? -1 : $5);
    if (!first) printf ","; first = 0;
    printf "{\"name\":\"%s\",\"value\":\"%s\",\"domain\":\"%s\",\"path\":\"%s\",\"expires\":%s,\"httpOnly\":%s,\"secure\":%s,\"sameSite\":\"Lax\"}", \
      $6, $7, dom, $3, expires, httpOnly, secure
  }
  END { printf "]" }
' "$JAR")
printf '{"cookies":%s,"origins":[]}\n' "$cookie_json" > "$STORAGE_PATH"

cookie_count=$(awk -F'\t' 'NF>=7' "$JAR" | wc -l | tr -d ' ')
if [ "$http_code" = "200" ] && [ "${cookie_count:-0}" -ge 1 ]; then
  echo "OK: login succeeded (HTTP $http_code, ${cookie_count} cookie(s))."
  echo "storageState written to: $STORAGE_PATH"
else
  echo "WARN: login returned HTTP $http_code with ${cookie_count} cookie(s)." >&2
  echo "Check that the app is up, the credentials are right and APP_LOGIN_* match the form." >&2
  exit 2
fi
