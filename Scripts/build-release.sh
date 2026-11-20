#!/bin/bash
set -euo pipefail
project=$(cd "$(dirname "$0")/.." && pwd)
output="$project/build"
app="$output/Codex Restore.app"
resources="$app/Contents/Resources"
version=$(plutil -extract CFBundleShortVersionString raw "$project/Sources/Info.plist")
stage=$(mktemp -d "${TMPDIR:-/tmp}/codex-restore-dmg.XXXXXXXX")
trap 'rmdir "$stage" 2>/dev/null || true' EXIT
mkdir -p "$app/Contents/MacOS" "$resources/Scripts"
xcrun swiftc -parse-as-library -O -target arm64-apple-macosx14.0 \
    -o "$app/Contents/MacOS/CodexRestore" "$project/Sources/CodexBackup.swift"
xcrun actool --compile "$resources" --app-icon CodexBackup --platform macosx \
    --minimum-deployment-target 14.0 --output-partial-info-plist "$output/icon-info.plist" \
    "$project/Sources/CodexBackup.icon"
for script in alle-codex-mcp-backups.py codex-einzeln-wiederherstellen.py; do
    install -m 755 "$project/Scripts/$script" "$resources/Scripts/$script"
done
install -m 755 "$project/MCP-Wiederherstellung/MCP-Server-Ort ändern.command" "$resources/Scripts/MCP-Server-Ort ändern.command"
install -m 644 "$project/Sources/Info.plist" "$app/Contents/Info.plist"
"$project/Scripts/build-monitor-helper.sh" "$app/Contents/Helpers/Codex Monitor.app"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
ditto -c -k --norsrc --noextattr --noqtn --keepParent "$app" "$output/Codex-Restore-$version-macOS-arm64.zip"
trap 'python3 -c "import shutil,sys; shutil.rmtree(sys.argv[1])" "$stage"' EXIT
ditto --norsrc --noextattr --noqtn "$app" "$stage/$(basename "$app")"
ln -s /Applications "$stage/Applications"
hdiutil create -ov -format UDZO -volname "Codex Restore $version" -srcfolder "$stage" \
    "$output/Codex-Restore-$version-macOS-arm64.dmg"
(
    cd "$output"
    shasum -a 256 "Codex-Restore-$version-macOS-arm64.zip" "Codex-Restore-$version-macOS-arm64.dmg" > SHA256SUMS.txt
)
