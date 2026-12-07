#!/usr/bin/env bash
# activate.sh — deploy the QA commands and register the MCP servers for your user.
#
# Usage:
#   bash scripts/activate.sh --all            # deploy all commands + register MCP servers
#   bash scripts/activate.sh --mcp-lean       # playwright + atlassian + filesystem only (daily QA)
#   bash scripts/activate.sh --mcp            # full set: lean + figma + chrome-devtools
#   bash scripts/activate.sh <command-name>   # deploy one command (e.g. qa-review)
#   bash scripts/activate.sh --help
#
# Needs: APP_SRC_PATH (lean and full), FIGMA_API_KEY (full). Both come from ~/.claude.env.

set -e

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
COMMANDS_DIR="$HOME/.claude/commands"

# Keep in sync with the ${AI_QA_AGENTS_PATH} placeholder in mcp.json.
AI_QA_AGENTS_PATH="${AI_QA_AGENTS_PATH:-$REPO_DIR}"
APP_STORAGE="$AI_QA_AGENTS_PATH/.claude/.auth/app-storage.default.json"

usage() {
    cat <<'USAGE'
Usage: bash scripts/activate.sh <command-name> | --mcp | --mcp-lean | --all | --help

  --mcp-lean  Register playwright + atlassian + filesystem (daily functional QA)
  --mcp       Register the full set: lean + figma + chrome-devtools
  --all       Deploy all commands, then register the full MCP set
  <name>      Deploy one command from commands/<name>.md
USAGE
    echo ""
    echo "Commands available:"
    for f in "$REPO_DIR/commands/"*.md; do
        echo "  $(basename "$f" .md)"
    done
}

ensure_output_dirs() {
    mkdir -p "$REPO_DIR/.claude/output/commands" "$REPO_DIR/.claude/output/agents" "$REPO_DIR/.claude/output/logs"
    install_hooks
}

install_hooks() {
    # pre-commit: refuse a commit whose staged command/skill files carry a stale `changed:`.
    local hooks_dir="$REPO_DIR/.git/hooks"
    [[ -d "$hooks_dir" ]] || return 0
    cp "$REPO_DIR/scripts/check-changed.sh" "$hooks_dir/pre-commit"
    chmod +x "$hooks_dir/pre-commit"
}

deploy_command() {
    local name="$1" src="$REPO_DIR/commands/${1}.md" dest="$COMMANDS_DIR/${1}.md"
    [[ -f "$src" ]] || { echo "Error: $src not found." >&2; exit 1; }
    mkdir -p "$COMMANDS_DIR"
    # Prefer a symlink: edits to commands/ are live at once. An existing regular file is copied over.
    if [[ -L "$dest" ]] || [[ ! -e "$dest" ]]; then
        ln -sfn "$src" "$dest"
        echo "Linked:   $dest → $src"
    else
        cp "$src" "$dest"
        echo "Deployed: $src → $dest"
    fi
}

require() {  # require VAR...: stop when a variable is unset
    local missing=() v
    for v in "$@"; do [[ -z "${!v:-}" ]] && missing+=("$v"); done
    if [[ ${#missing[@]} -gt 0 ]]; then
        echo "Error: not set: ${missing[*]}. Add to ~/.claude.env, open a new shell, re-run." >&2
        exit 1
    fi
    command -v claude &>/dev/null || { echo "Error: claude CLI is required." >&2; exit 1; }
}

add_core() {
    for name in chrome-devtools playwright figma atlassian filesystem; do
        claude mcp remove --scope user "$name" 2>/dev/null || true
    done
    # --isolated: a persistent Chrome profile cannot take a storage-state file, so isolated mode
    # starts a fresh context from the file written by scripts/app-login.sh.
    claude mcp add --scope user playwright \
        -- npx -y @playwright/mcp@0.0.81 --browser chrome --isolated --storage-state "$APP_STORAGE"
    claude mcp add --scope user --transport http atlassian https://mcp.atlassian.com/v1/mcp
    # The path is a fallback: the filesystem server follows the MCP roots Claude Code sends
    # (working directory + permissions.additionalDirectories). Open the session in the app
    # checkout, or add it there.
    claude mcp add --scope user filesystem \
        -e "APP_SRC_PATH=${APP_SRC_PATH}" \
        -- npx -y @modelcontextprotocol/server-filesystem "${APP_SRC_PATH}"
}

apply_mcp_lean() {
    require APP_SRC_PATH
    add_core
    echo "✓ Lean MCP set registered (playwright, atlassian, filesystem). Restart Claude Code."
    echo "  Design review:  bash scripts/enable-figma.sh    Bug reports:  bash scripts/enable-devtools.sh"
    claude mcp list
}

apply_mcp() {
    require APP_SRC_PATH FIGMA_API_KEY
    add_core
    claude mcp add --scope user chrome-devtools -- npx chrome-devtools-mcp@1.9.0
    claude mcp add --scope user figma -e "FIGMA_API_KEY=${FIGMA_API_KEY}" \
        -- npx -y figma-developer-mcp@0.13.2 --stdio
    echo "✓ MCP servers registered. Restart Claude Code, then run /mcp to verify."
    claude mcp list
}

case "${1:-}" in
    ""|-h|--help) usage ;;
    --mcp)        ensure_output_dirs; apply_mcp ;;
    --mcp-lean)   ensure_output_dirs; apply_mcp_lean ;;
    --all)
        ensure_output_dirs
        for cmd_file in "$REPO_DIR/commands/"*.md; do
            # skip placeholder files that are empty or just comments
            if grep -qv '^\s*#\|^\s*$' "$cmd_file" 2>/dev/null; then
                deploy_command "$(basename "$cmd_file" .md)"
            fi
        done
        apply_mcp
        ;;
    *) ensure_output_dirs; deploy_command "$1" ;;
esac
