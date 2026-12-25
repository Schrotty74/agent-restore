#!/bin/bash
set -u
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:$PATH"
cd "$(dirname "$0")" || exit 1

backup_script=''
if [ -f '../Sources/Info.plist' ]; then
    backup_script='./alle-codex-mcp-backups.py'
elif [ -f 'Agent Restore.app/Contents/Resources/Scripts/alle-codex-mcp-backups.py' ]; then
    backup_script='Agent Restore.app/Contents/Resources/Scripts/alle-codex-mcp-backups.py'
elif [ -f '/Applications/Agent Restore.app/Contents/Resources/Scripts/alle-codex-mcp-backups.py' ]; then
    backup_script='/Applications/Agent Restore.app/Contents/Resources/Scripts/alle-codex-mcp-backups.py'
elif [ -f 'Codex Restore.app/Contents/Resources/Scripts/alle-codex-mcp-backups.py' ]; then
    backup_script='Codex Restore.app/Contents/Resources/Scripts/alle-codex-mcp-backups.py'
fi
if [ -z "$backup_script" ]; then
    printf '%s\n' 'Das Sicherungsskript wurde nicht gefunden. Lege den Starter neben Agent Restore.app oder installiere Agent Restore in /Applications.' >&2
    if [ -t 0 ]; then read -r -p 'Enter zum Schließen.' _; fi
    exit 1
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
    printf '%s\n' 'Wähle zuerst in Agent Restore den lokalen Sicherungsordner aus.' >&2
    if [ -t 0 ]; then read -r -p 'Enter zum Schließen.' _; fi
    exit 1
fi

provider_has_local_data() {
    case "$1" in
        codex)
            [ -e "${CODEX_HOME:-$HOME/.codex}" ]
            ;;
        antigravity)
            [ -e "$HOME/.gemini/config" ] || [ -e "$HOME/.gemini/antigravity" ]
            ;;
        claude)
            [ -e "$HOME/Library/Application Support/Claude" ] || [ -e "$HOME/.claude" ]
            ;;
        *)
            return 1
            ;;
    esac
}

if [ "${CODEX_RESTORE_PROVIDERS+x}" != x ]; then
    has_provider_prefs=0
    provider_list=''
    for pair in 'backupIncludeCodex:codex' 'backupIncludeAntigravity:antigravity' 'backupIncludeClaude:claude'; do
        pref_key=${pair%%:*}
        provider_name=${pair#*:}
        include_provider=0
        if pref_val=$(/usr/bin/defaults read "$domain" "$pref_key" 2>/dev/null); then
            has_provider_prefs=1
            [ "$pref_val" = '1' ] && include_provider=1
        elif provider_has_local_data "$provider_name"; then
            include_provider=1
        fi
        if [ "$include_provider" -eq 1 ]; then
            if [ -n "$provider_list" ]; then
                provider_list="$provider_list,$provider_name"
            else
                provider_list="$provider_name"
            fi
        fi
    done
    if [ "$has_provider_prefs" -eq 1 ]; then
        export CODEX_RESTORE_PROVIDERS="$provider_list"
    fi
fi
if [ "${CODEX_RESTORE_INCLUDE_MCPS+x}" != x ]; then
    if mcp_pref=$(/usr/bin/defaults read "$domain" backupIncludeMCPs 2>/dev/null); then
        if [ "$mcp_pref" = '0' ] || [ "$mcp_pref" = '1' ]; then
            export CODEX_RESTORE_INCLUDE_MCPS="$mcp_pref"
        fi
    fi
fi

CODEX_RESTORE_LOCAL="${local_folder%/MCP-Wiederherstellung}" \
CODEX_RESTORE_CLOUD="${second_folder%/MCP-Wiederherstellung}" \
python3 -B -u "$backup_script" "$@"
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
