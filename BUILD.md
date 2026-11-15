# Build Codex Restore

Use an Apple silicon Mac with Xcode or compatible command-line developer tools. The SDK must support SwiftUI Liquid Glass and the asset compiler must support Icon Composer files. The release build was produced with the macOS 27.2 SDK. The app has a macOS 14 deployment target. The build also uses Python 3 for temporary directory cleanup.

From any checkout location, run:

```sh
./Scripts/build-release.sh
```

The build creates the signed app, ZIP, DMG and SHA-256 checksums under `build/`. The scripts and icon are packaged in the app. The signing step uses an ad hoc signature, so it requires no signing account or certificate.

## Existing backup layout

Select one prepared local backup folder and, optionally, a second prepared folder. Each needs an `MCP-Wiederherstellung` directory with `MCP.AppleMail`, `MCP.PhotoCraft`, `MCP.WordCraft` and `MCP.PixelmatorPro` folders. Each folder needs its launcher, instructions and shared start helper. Apple Mail also needs its JavaScript and Swift helpers and one compatible encrypted sparse image. The other three folders each need a matching `.tar.gz` archive and SHA-256 file. The first backup folder also needs a recognized Codex configuration ZIP.

See the [shared MCP directory guide](MCP-Wiederherstellung/MCP-Server-Ort.md) and each server's `ANLEITUNG.md` for the existing recovery workflow. The example launchers in this repository accompany your own archives. Keep your existing launchers if they were customized for those archives.

## Run a backup from Terminal

Select the local backup folder in Codex Restore. Set a second folder if you want an extra copy. In Finder, double-click `Scripts/Alle Codex- und MCP-Backups.command`, or run this from the repository folder:

```sh
./Scripts/"Alle Codex- und MCP-Backups.command"
```

The launcher reads the current folder selections on every run, even when the app is closed. If you change a folder in the app, the next run uses the new location. Add `--check` to verify the prerequisites without starting a backup.

To specify folders directly, replace both example paths below with the full paths to your prepared backup folders. Each folder should contain `MCP-Wiederherstellung`.

```sh
CODEX_RESTORE_LOCAL='/path/to/local backup folder' \
CODEX_RESTORE_CLOUD='/path/to/second backup folder' \
python3 Scripts/alle-codex-mcp-backups.py
```

For a local-only backup, use `CODEX_RESTORE_CLOUD=''`. To check the prerequisites without starting a backup, add `--check` after the script name. The script uses standard paths relative to your home folder to locate the Codex configuration, MCP configuration and shared server locator.
