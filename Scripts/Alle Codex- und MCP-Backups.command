#!/bin/bash
set -u
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:$PATH"
cd "$(dirname "$0")" || exit 1
if ! command -v python3 >/dev/null; then echo 'Python 3 fehlt.'; read -r -p 'Enter zum Schließen.'; exit 1; fi
python3 ./alle-codex-mcp-backups.py
status=$?
echo
if [ "$status" -ne 0 ]; then
  echo 'Sicherung nicht vollständig. Bitte die Meldung oben beachten.'
  read -r -p 'Enter zum Schließen.'
  exit "$status"
fi
terminal_tty=$(tty 2>/dev/null || true)
if [ -n "$terminal_tty" ] && [ "$terminal_tty" != 'not a tty' ]; then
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
