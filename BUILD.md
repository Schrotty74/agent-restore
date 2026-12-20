# Build Agent Restore

Use an Apple silicon Mac with Xcode or compatible command-line developer tools. The SDK must support SwiftUI Liquid Glass, and the asset compiler must support Icon Composer files. Builds target macOS 14 or later. The build script uses Python 3 to clean up temporary files.

From any checkout location, run:

```sh
./Scripts/build-release.sh
```

The build creates the ad hoc-signed `Agent Restore.app`, `Agent-Restore-<version>-macOS-arm64.zip`, `Agent-Restore-<version>-macOS-arm64.dmg`, and `SHA256SUMS.txt` under `build/`. Run `./Scripts/build-release.sh --app-only` to build only the signed app.

To read compressed Codex sessions, the build links a Zstandard decoder into the app. It downloads the pinned Zstandard source archive when missing from `build/dependencies/`, verifies its SHA-256 checksum, and bundles its license with the app.

All helper scripts are bundled into `Contents/Resources/Scripts/`, including `alle-codex-mcp-backups.py`, `codex-einzeln-wiederherstellen.py`, and `ai-chat-helper.py`.

## Existing backup layout

Select a local backup folder and, optionally, a second folder. When MCP backups are enabled, each folder needs `MCP-Wiederherstellung` containing `MCP.AppleMail`, `MCP.PhotoCraft`, `MCP.WordCraft`, and `MCP.PixelmatorPro`, each with its launcher, instructions, and shared start helper. Apple Mail also needs its JavaScript and Swift helpers and one compatible encrypted sparse image. The other three folders each need a matching `.tar.gz` archive and SHA-256 file. When Codex is selected, the first backup folder also needs a recognized Codex ZIP.

See the [shared MCP directory guide](MCP-Wiederherstellung/MCP-Server-Ort.md) and each server's `ANLEITUNG.md` for details. Keep your existing launchers if they were customized for your archives.

## Run a backup from Terminal

Select the local backup folder in Agent Restore and, optionally, a second folder. Double-click `Scripts/Alle Codex- und MCP-Backups.command` in Finder, or run it from the repository folder:

```sh
./Scripts/"Alle Codex- und MCP-Backups.command"
```

Outside a source checkout, the launcher searches for `alle-codex-mcp-backups.py` inside `Agent Restore.app` in the same folder, then `/Applications/Agent Restore.app`, and falls back to `Codex Restore.app` in the same folder. It reads the saved folder selections on every run, even when the app is closed. Add `--check` to verify prerequisites without changing any files.

You can also invoke the Python script directly:

```sh
CODEX_RESTORE_LOCAL='/path/to/local backup folder' \
CODEX_RESTORE_CLOUD='/path/to/second backup folder' \
CODEX_RESTORE_PROVIDERS='codex,antigravity,claude' \
CODEX_RESTORE_INCLUDE_MCPS='1' \
python3 Scripts/alle-codex-mcp-backups.py
```

Set `CODEX_RESTORE_CLOUD=''` for a local-only run, or `CODEX_RESTORE_INCLUDE_MCPS='0'` to back up AI configurations without touching MCP archives or prompting for the Mail password. If `CODEX_RESTORE_PROVIDERS` is omitted, the script backs up Codex plus any other locally detected provider (Antigravity, Claude). Add `--check` after the script name for a dry-run prerequisite check.
