#!/bin/bash
set -euo pipefail
project=$(cd "$(dirname "$0")/.." && pwd)
output="$project/build"
app="$output/Agent Restore.app"
resources="$app/Contents/Resources"
version=$(plutil -extract CFBundleShortVersionString raw "$project/Sources/Info.plist")
stage=$(mktemp -d "${TMPDIR:-/tmp}/codex-restore-dmg.XXXXXXXX")
trap 'python3 -c "import shutil,sys; shutil.rmtree(sys.argv[1])" "$stage"' EXIT

# The app links the decoder built from pinned Zstandard sources.
zstd_version=1.5.7
zstd_checksum=eb33e51f49a15e023950cd7825ca74a4a2b43db8354825ac24fc1b7ee09e6fa3
dependencies="$output/dependencies"
zstd_archive="$dependencies/zstd-$zstd_version.tar.gz"
mkdir -p "$dependencies"
if [ ! -f "$zstd_archive" ]; then
    curl --fail --silent --show-error --location \
        "https://github.com/facebook/zstd/releases/download/v$zstd_version/zstd-$zstd_version.tar.gz" \
        -o "$stage/zstd.tar.gz"
    printf '%s  %s\n' "$zstd_checksum" "$stage/zstd.tar.gz" | shasum -a 256 -c
    mv "$stage/zstd.tar.gz" "$zstd_archive"
else
    printf '%s  %s\n' "$zstd_checksum" "$zstd_archive" | shasum -a 256 -c
fi
tar -xzf "$zstd_archive" -C "$stage"
zstd="$stage/zstd-$zstd_version"
decoder="$zstd/build/single_file_libs"
(cd "$decoder" && ./create_single_file_decoder.sh)
xcrun clang -target arm64-apple-macosx14.0 -O2 -c "$decoder/zstddeclib.c" -o "$stage/zstddeclib.o"

mkdir -p "$app/Contents/MacOS" "$resources/Scripts"
rm -rf "$resources/Scripts/__pycache__"
xcrun swiftc -parse-as-library -O -target arm64-apple-macosx14.0 \
    -I "$zstd/lib" -Xlinker "$stage/zstddeclib.o" \
    -o "$app/Contents/MacOS/CodexRestore" "$project"/Sources/*.swift
install -m 644 "$zstd/LICENSE" "$resources/Zstandard-LICENSE.txt"
xcrun actool --compile "$resources" --app-icon CodexBackup --platform macosx \
    --minimum-deployment-target 14.0 --output-partial-info-plist "$output/icon-info.plist" \
    "$project/Sources/CodexBackup.icon"
install -m 644 "$project/Scripts/backup_spec.py" "$resources/Scripts/backup_spec.py"
install -m 644 "$project/Scripts/restore_preview.py" "$resources/Scripts/restore_preview.py"
for script in alle-codex-mcp-backups.py codex-einzeln-wiederherstellen.py ai-chat-helper.py simulate-restore.py; do
    install -m 755 "$project/Scripts/$script" "$resources/Scripts/$script"
done
install -m 755 "$project/MCP-Wiederherstellung/MCP-Server-Ort ändern.command" "$resources/Scripts/MCP-Server-Ort ändern.command"
install -m 644 "$project/Sources/Info.plist" "$app/Contents/Info.plist"
"$project/Scripts/build-monitor-helper.sh" "$app/Contents/Helpers/Codex Monitor.app"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
if [ "${1:-}" = --app-only ]; then exit 0; fi
ditto -c -k --norsrc --noextattr --noqtn --keepParent "$app" "$output/Agent-Restore-$version-macOS-arm64.zip"
mkdir "$stage/dmg"
ditto --norsrc --noextattr --noqtn "$app" "$stage/dmg/$(basename "$app")"
ln -s /Applications "$stage/dmg/Applications"
hdiutil create -ov -format UDZO -volname "Agent Restore $version" -srcfolder "$stage/dmg" \
    "$output/Agent-Restore-$version-macOS-arm64.dmg"
(
    cd "$output"
    shasum -a 256 "Agent-Restore-$version-macOS-arm64.zip" "Agent-Restore-$version-macOS-arm64.dmg" > SHA256SUMS.txt
)
