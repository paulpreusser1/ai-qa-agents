#!/usr/bin/env bash
# Enable the Chrome DevTools MCP server (opt-in: design review, bug reports). Restart Claude Code after.
set -e
command -v claude &>/dev/null || { echo "Error: claude CLI not found." >&2; exit 1; }
claude mcp remove --scope user chrome-devtools 2>/dev/null || true
claude mcp add --scope user chrome-devtools -- npx chrome-devtools-mcp@1.9.0
echo "✓ Chrome DevTools MCP enabled. Restart Claude Code. Disable: bash scripts/disable-devtools.sh"
