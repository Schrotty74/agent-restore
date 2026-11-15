#!/bin/bash
set -u
cd "$(dirname "$0")" || exit 1
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:$PATH"
if ! command -v node >/dev/null || ! command -v npx >/dev/null; then
  printf '\nNode.js ab Version 20 fehlt. Bitte zuerst Node.js von nodejs.org installieren.\n'
  read -r -p 'Zum Schließen Eingabetaste drücken.' _
  exit 1
fi
node "$(pwd)/wiederherstellen.mjs"
result=$?
printf '\n'
read -r -p 'Zum Schließen Eingabetaste drücken.' _
exit "$result"
