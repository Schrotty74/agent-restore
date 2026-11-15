#!/bin/bash
set -e
if [ ! -x "$HOME/.local/bin/mcp-server-start" ]; then echo 'Bitte zuerst einen MCP wiederherstellen.'; read -r -p 'Enter zum Schließen.'; exit 1; fi
"$HOME/.local/bin/mcp-server-start" select
read -r -p 'Enter zum Schließen.'
