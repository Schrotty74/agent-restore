#!/bin/bash
set -euo pipefail
project=$(cd "$(dirname "$0")/.." && pwd)
source_dir="$project/Sources/CodexMonitorHelper"
app="${1:?App output path required}"
work=$(mktemp -d "${TMPDIR:-/tmp}/codex-monitor-icon.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
assets="$work/Icons.xcassets"
mkdir -p "$assets" "$app/Contents/"{MacOS,Resources,Library/LaunchAgents}
iconutil -c iconset "$source_dir/CodexMonitor.icns" -o "$work/CodexMonitor.iconset"
icons="$assets/CodexMonitor.appiconset"
mv "$work/CodexMonitor.iconset" "$icons"
python3 - "$assets" "$icons" <<'PY'
import json
import sys
from pathlib import Path

assets, icons = map(Path, sys.argv[1:])
info = {"version": 1, "author": "xcode"}
(assets / "Contents.json").write_text(json.dumps({"info": info}))
images = []
for size in (16, 32, 128, 256, 512):
    for scale in (1, 2):
        dimensions = f"{size}x{size}"
        suffix = "@2x" if scale == 2 else ""
        name = f"icon_{dimensions}{suffix}.png"
        if (icons / name).is_file():
            images.append({"filename": name, "idiom": "mac", "size": dimensions, "scale": f"{scale}x"})
(icons / "Contents.json").write_text(json.dumps({"images": images, "info": info}))
PY
xcrun actool --compile "$app/Contents/Resources" --app-icon CodexMonitor --platform macosx \
    --minimum-deployment-target 14.0 --output-partial-info-plist "$work/icon-info.plist" "$assets"
xcrun swiftc -swift-version 6 -warnings-as-errors -O -target arm64-apple-macosx14.0 \
    "$source_dir/main.swift" -o "$app/Contents/MacOS/CodexMonitor"
install -m 644 "$source_dir/Info.plist" "$app/Contents/Info.plist"
install -m 644 "$source_dir/CodexMonitor.icns" "$app/Contents/Resources/CodexMonitor.icns"
install -m 755 "$source_dir/monitor-agent.sh" "$app/Contents/Resources/monitor-agent.sh"
install -m 644 "$source_dir/com.local.codex-monitor-agent.plist" "$app/Contents/Library/LaunchAgents/"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
