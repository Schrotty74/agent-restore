#!/bin/bash
set -eu
cd "$(dirname "$0")"
NAME="WordCraft"
/bin/bash ./mcp-server-start install
DEST=$(/bin/bash ./mcp-server-start root)
if ! /usr/bin/shasum -a 256 -c "$NAME.sha256"; then echo 'Sicherung beschädigt; nichts installiert.'; read -r -p 'Enter zum Schließen.'; exit 1; fi
if [ -e "$DEST/$NAME" ] || [ -e "/Applications/$NAME.app" ]; then echo 'MCP-Ordner oder App vorhanden. Es wurde nichts überschrieben. Auf einem neuen Mac erneut ausführen oder bestehende Installation manuell prüfen.'; read -r -p 'Enter zum Schließen.'; exit 1; fi
TMPDIR_RESTORE=$(/usr/bin/mktemp -d "${TMPDIR:-/tmp/}mcp-restore.XXXXXXXX")
trap '/bin/rm -rf "$TMPDIR_RESTORE"' EXIT
/usr/bin/tar -xzf "$NAME.tar.gz" -C "$TMPDIR_RESTORE"
test -d "$TMPDIR_RESTORE/$NAME" && test -d "$TMPDIR_RESTORE/$NAME.app"
/bin/mkdir -p "$DEST"
/usr/bin/ditto "$TMPDIR_RESTORE/$NAME" "$DEST/$NAME"
/usr/bin/ditto "$TMPDIR_RESTORE/$NAME.app" "/Applications/$NAME.app"
CODEX=$(command -v codex || true)
if [ -z "$CODEX" ] && [ -x '/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex' ]; then CODEX='/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex'; fi
if [ -z "$CODEX" ]; then echo 'Codex nicht gefunden. Bitte zuerst installieren und die Registrierung laut Anleitung vornehmen.'
elif "$CODEX" mcp get wordcraft-app >/dev/null 2>&1; then echo 'Vorhandene WordCraft-Registrierung bleibt unverändert.'
else "$CODEX" mcp add wordcraft-app -- /bin/bash -c 'exec "$HOME/.local/bin/mcp-server-start" run wordcraft-app'; fi
echo 'Fertig. Bitte die Anleitung für die verbleibende Einrichtung lesen und Codex neu starten.'
read -r -p 'Enter zum Schließen.'
