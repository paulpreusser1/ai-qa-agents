#!/usr/bin/env bash
# Enable the Figma MCP server (opt-in: design review). Needs FIGMA_API_KEY from ~/.claude.env.
# Restart Claude Code after.
set -e
[[ -n "${FIGMA_API_KEY:-}" ]] || { echo "Error: FIGMA_API_KEY is not set (add it to ~/.claude.env, open a new shell)." >&2; exit 1; }
command -v claude &>/dev/null || { echo "Error: claude CLI not found." >&2; exit 1; }
claude mcp remove --scope user figma 2>/dev/null || true
claude mcp add --scope user figma -e "FIGMA_API_KEY=${FIGMA_API_KEY}" \
    -- npx -y figma-developer-mcp@0.13.2 --stdio
echo "✓ Figma MCP enabled. Restart Claude Code. Disable: bash scripts/disable-figma.sh"
