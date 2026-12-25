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

## First-time backup layout (without existing archives)

If you are starting with an empty backup folder, the required setup depends on which checkboxes you enable in **KI & MCPs**:

- **Antigravity and/or Claude only (MCPs unchecked):** No pre-existing archives are needed. Create an empty local backup folder (and, if desired, a second separate folder not nested inside the first), select it in Agent Restore, and start the backup.
- **Codex (MCPs unchecked):** Codex requires the six local paths (`~/.codex/skills`, `~/.codex/plugins`, `~/.codex/config.toml`, `~/.codex/AGENTS.md`, `~/.codex/hooks.json`, and `~/.agents/.skill-lock.json`) plus one recognized Codex ZIP in the first backup folder. To create a minimal seed archive before the first run:

  ```sh
  BACKUP_DIR="/path/to/local backup folder"
  TMP_SEED=$(mktemp -d)
  mkdir -p "$TMP_SEED/codex sicherung/.codex"
  cp "$HOME/.codex/AGENTS.md" "$TMP_SEED/codex sicherung/.codex/AGENTS.md"
  /usr/bin/ditto -c -k --sequesterRsrc --keepParent \
    "$TMP_SEED/codex sicherung" "$BACKUP_DIR/codex sicherung.zip"
  rm -rf "$TMP_SEED"
  ```

  The first backup run uses this seed archive and writes a full `codex sicherung <date>.zip`.

- **Adding MCP backups (MCPs checked):**
  1. Ensure the local MCP setup is in place: `~/.config/mcp-server/root` pointing to a server directory containing only `macos-mcp`, `PhotoCraft`, `WordCraft`, and `PixelmatorPro`; `~/.local/bin/mcp-server-start`; `~/.config/macos-mcp/mail.json` with valid Keychain references; and `/Applications/PhotoCraft.app` plus `/Applications/WordCraft.app`.
  2. Copy `MCP-Wiederherstellung/` from this repository into each selected backup folder.
  3. Create one encrypted sparse image inside `MCP-Wiederherstellung/MCP.AppleMail/` named `MCP Plugin Backup Finder <YYYY-MM-DD HH-MM-SS>.sparseimage` containing three directories at its root: `source/` (with `package.json` matching `macos-mcp/package.json` and `scripts/build.mjs`), `installed-snapshot/`, and `local-private/`.
  4. In `MCP.PhotoCraft/`, `MCP.WordCraft/`, and `MCP.PixelmatorPro/`, create an initial `<Name>.tar.gz` and matching `<Name>.sha256` (so the first run can rotate them into `Vorherige Sicherung/`). If you use a second backup folder, copy the same initial image and `.tar.gz`/`.sha256` files there as well.

Before running the first backup, verify all prerequisites without modifying any files:

```sh
./Scripts/"Alle Codex- und MCP-Backups.command" --check
```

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
