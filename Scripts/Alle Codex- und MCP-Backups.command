#!/bin/bash
set -u
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:$PATH"
cd "$(dirname "$0")" || exit 1

backup_script='Codex Restore.app/Contents/Resources/Scripts/alle-codex-mcp-backups.py'
if [ -f '../Sources/Info.plist' ]; then
    backup_script='./alle-codex-mcp-backups.py'
fi

domain=io.github.schrotty74.codexrestore
if [ "${CODEX_RESTORE_LOCAL+x}" = x ]; then
    local_folder=$CODEX_RESTORE_LOCAL
    second_folder=${CODEX_RESTORE_CLOUD:-}
else
    local_folder=$(/usr/bin/defaults read "$domain" localBackupFolder 2>/dev/null) || local_folder=''
    second_folder=$(/usr/bin/defaults read "$domain" secondBackupFolder 2>/dev/null) || second_folder=''
fi
if [ -z "$local_folder" ]; then
    printf '%s\n' 'Wähle zuerst in Codex Restore den lokalen Sicherungsordner aus.' >&2
    if [ -t 0 ]; then read -r -p 'Enter zum Schließen.' _; fi
    exit 1
fi

CODEX_RESTORE_LOCAL="${local_folder%/MCP-Wiederherstellung}" \
CODEX_RESTORE_CLOUD="${second_folder%/MCP-Wiederherstellung}" \
python3 -u "$backup_script" "$@"
status=$?
if [ "$status" -ne 0 ]; then
    if [ -t 0 ]; then read -r -p 'Enter zum Beenden.' _; fi
    exit "$status"
fi

if [ "$#" -eq 0 ] && [ "${TERM_PROGRAM:-}" = Apple_Terminal ] && terminal_tty=$(tty); then
    /usr/bin/osascript - "$terminal_tty" <<'APPLESCRIPT' >/dev/null 2>&1 &
on run argv
    delay 1
    tell application "Terminal"
        repeat with terminalWindow in windows
            if (count of tabs of terminalWindow) is 1 then
                if tty of selected tab of terminalWindow is item 1 of argv then
                    close terminalWindow
                    exit repeat
                end if
            end if
        end repeat
    end tell
end run
APPLESCRIPT
fi
exit 0
