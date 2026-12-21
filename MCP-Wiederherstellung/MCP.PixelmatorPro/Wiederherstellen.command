#!/bin/bash
set -eu
cd "$(dirname "$0")"
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:$PATH"
NAME="PixelmatorPro"
/bin/bash ./mcp-server-start install
DEST=$(/bin/bash ./mcp-server-start root)
if ! /usr/bin/shasum -a 256 -c "$NAME.sha256"; then
    echo 'Sicherung beschädigt; nichts installiert.'
    read -r -p 'Enter zum Schließen.' _
    exit 1
fi
if [ -e "$DEST/$NAME" ]; then
    echo 'PixelmatorPro ist bereits vorhanden. Nichts überschrieben.'
    read -r -p 'Enter zum Schließen.' _
    exit 1
fi
if ! command -v node >/dev/null 2>&1; then
    echo 'Node.js fehlt. Bitte zuerst installieren.'
    read -r -p 'Enter zum Schließen.' _
    exit 1
fi
TMPDIR_RESTORE=$(/usr/bin/mktemp -d "${TMPDIR:-/tmp/}mcp-restore.XXXXXXXX")
trap '/bin/rm -rf "$TMPDIR_RESTORE"' EXIT
/usr/bin/tar -xzf "$NAME.tar.gz" -C "$TMPDIR_RESTORE"
test -d "$TMPDIR_RESTORE/$NAME"
/bin/mkdir -p "$DEST"
/usr/bin/ditto "$TMPDIR_RESTORE/$NAME" "$DEST/$NAME"
CODEX=$(command -v codex || true)
if [ -z "$CODEX" ] && [ -x '/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex' ]; then
    CODEX='/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex'
fi
if [ -z "$CODEX" ]; then
    echo 'Codex fehlt. Registrierung laut Anleitung nachholen.'
elif "$CODEX" mcp get pixelmator-pro >/dev/null 2>&1; then
    echo 'Vorhandene Registrierung bleibt erhalten.'
else
    "$CODEX" mcp add pixelmator-pro -- /bin/bash -c 'exec "$HOME/.local/bin/mcp-server-start" run pixelmator-pro'
fi
echo 'Fertig. Pixelmator Pro installieren und Codex neu starten.'
read -r -p 'Enter zum Schließen.' _
