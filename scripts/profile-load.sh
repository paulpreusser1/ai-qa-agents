#!/usr/bin/env bash
# SessionStart hook: load the app profile for this session (profiles/README.md).
#
#   1. profile = $APP_PROFILE, else default.
#   2. Every KEY=VALUE line of profiles/<profile>.env, then of the optional overlay
#      profiles/<profile>.local.env, is appended as `export KEY='VALUE'` to $CLAUDE_ENV_FILE,
#      which Claude Code applies to every later Bash tool call.
#   3. For a profile other than default, APP_API_TOKEN is exported from ~/.claude.env.<profile>
#      when present. Username and password are never exported; app-login.sh reads them itself.
#   4. One banner line on stdout, which lands in the session context.
#
# A missing profile file prints a hint and exits 0: a session must never fail to start here.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROFILES="$REPO_ROOT/profiles"
profile="${APP_PROFILE:-default}"
profile_file="$PROFILES/$profile.env"
secret_file="$HOME/.claude.env.$profile"
env_out="${CLAUDE_ENV_FILE:-/dev/null}"

emit() {  # emit KEY VALUE -> export KEY='VALUE'
  printf "export %s='%s'\n" "$1" "$(printf '%s' "$2" | sed "s/'/'\\\\''/g")" >> "$env_out"
}

if [ ! -f "$profile_file" ]; then
  echo "Profile: $profile — no profiles/$profile.env (copy profiles/default.env.example)"
  exit 0
fi

# Plain variables (bash 3.2 on macOS has no associative arrays), seeded from the environment.
banner_url="${APP_BASE_URL:-?}" banner_project="${COMPOSE_PROJECT_NAME:-}" banner_src="${APP_SRC_PATH:-?}"
load_file() {
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in ''|'#'*) continue ;; esac
    key="${line%%=*}"
    value="${line#*=}"
    [[ "$key" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || continue
    emit "$key" "$value"
    case "$key" in
      APP_BASE_URL) banner_url="$value" ;;
      COMPOSE_PROJECT_NAME) banner_project="$value" ;;
      APP_SRC_PATH) banner_src="$value" ;;
    esac
  done < "$1"
}
load_file "$profile_file"
[ -f "$PROFILES/$profile.local.env" ] && load_file "$PROFILES/$profile.local.env"

if [ "$profile" != "default" ] && [ -f "$secret_file" ]; then
  # `|| true`: a missing key must not end the script under pipefail.
  token="$({ grep -E '^(export +)?APP_API_TOKEN=' "$secret_file" || true; } | tail -n1 | cut -d= -f2- \
    | sed -e 's/^"//' -e 's/"$//' -e "s/^'//" -e "s/'$//")"
  [ -n "$token" ] && emit APP_API_TOKEN "$token"
fi

banner_stack=""
[ -n "$banner_project" ] && banner_stack=" — compose project $banner_project"
printf 'Profile: %s — app %s%s — source %s\n' \
  "$profile" "$banner_url" "$banner_stack" "$banner_src"
