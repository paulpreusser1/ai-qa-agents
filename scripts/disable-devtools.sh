#!/usr/bin/env bash
# Disable the Chrome DevTools MCP server. Restart Claude Code after.
set -e
command -v claude &>/dev/null || { echo "Error: claude CLI not found." >&2; exit 1; }
claude mcp remove --scope user chrome-devtools 2>/dev/null || true
echo "✓ Chrome DevTools MCP disabled. Restart Claude Code to apply."
