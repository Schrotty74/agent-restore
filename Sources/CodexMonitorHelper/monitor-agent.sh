#!/bin/bash
set -eu

export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:$PATH"
export PYTHONDONTWRITEBYTECODE=1

find_monitor_scripts() {
    python3 - <<'PY'
import os
import re
from pathlib import Path

codex = Path(os.environ.get('CODEX_HOME') or Path.home() / '.codex')
cache = codex / 'plugins/cache/codex-monitor/codex-monitor'
versions = []
for folder in cache.glob('*'):
    if not re.fullmatch(r'\d+\.\d+\.\d+', folder.name):
        continue
    scripts = folder / 'scripts'
    if all((scripts / name).is_file() for name in ('port_utils.sh', 'context_token_injector.py')):
        versions.append((tuple(map(int, folder.name.split('.'))), scripts))
if versions:
    print(max(versions)[1])
PY
}

find_codex_port() {
    local port
    while IFS= read -r port; do
        if codex_monitor_devtools_ready "$port"; then
            printf '%s\n' "$port"
            return
        fi
    done < <(/usr/sbin/lsof -nP -iTCP:9222-9300 -sTCP:LISTEN -Fn 2>/dev/null |
        /usr/bin/sed -nE 's/^n127\.0\.0\.1:([0-9]+)$/\1/p' | /usr/bin/sort -un)
}

while true; do
    scripts="$(find_monitor_scripts)"
    if [[ -n "$scripts" ]]; then
        source "$scripts/port_utils.sh"
        port="$(find_codex_port)"
        if [[ "${1:-}" == "--check" ]]; then
            printf 'Codex Monitor %s, Codex port %s\n' "$(basename "$(dirname "$scripts")")" "${port:-unavailable}"
            exit 0
        fi
        if [[ -n "$port" ]]; then
            python3 "$scripts/context_token_injector.py" --port "$port" --quiet || true
        fi
    elif [[ "${1:-}" == "--check" ]]; then
        printf '%s\n' 'Codex-Monitor-Plugin ist nicht installiert.' >&2
        exit 1
    fi
    sleep 5
done
