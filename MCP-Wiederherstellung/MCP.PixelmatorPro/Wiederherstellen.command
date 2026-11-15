#!/bin/bash
set -eu
cd "$(dirname "$0")"
/bin/bash ./mcp-server-start install
DEST=$(/bin/bash ./mcp-server-start root)
if ! shasum -a 256 -c PixelmatorPro.sha256; then echo 'Sicherung beschädigt.'; exit 1; fi
if [ -e "$DEST/PixelmatorPro" ]; then echo 'PixelmatorPro ist bereits vorhanden. Nichts überschrieben.'; exit 1; fi
if ! command -v node >/dev/null 2>&1; then echo 'Node.js fehlt. Bitte zuerst installieren.'; exit 1; fi
mkdir -p "$DEST"
tar -xzf PixelmatorPro.tar.gz -C "$DEST"
NODE=$(command -v node)
CODEX=$(command -v codex || true)
if [ -z "$CODEX" ] && [ -x '/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex' ]; then CODEX='/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex'; fi
if [ -z "$CODEX" ]; then echo 'Codex fehlt. Registrierung laut Anleitung nachholen.'
elif "$CODEX" mcp get pixelmator-pro >/dev/null 2>&1; then echo 'Vorhandene Registrierung bleibt erhalten.'
else "$CODEX" mcp add pixelmator-pro -- /bin/bash -c 'exec "$HOME/.local/bin/mcp-server-start" run pixelmator-pro'; fi
echo 'Fertig. Pixelmator Pro installieren und Codex neu starten.'
read -r -p 'Enter zum Schließen.'
