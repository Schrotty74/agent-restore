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

To use the same two backup folders as the app, select them once in Codex Restore. Then open Terminal in the repository folder and run:

```sh
(
  domain=io.github.schrotty74.codexrestore
  local_folder=$(defaults read "$domain" localBackupFolder 2>/dev/null) || local_folder=''
  second_folder=$(defaults read "$domain" secondBackupFolder 2>/dev/null) || second_folder=''
  if [ -z "$local_folder" ] || [ -z "$second_folder" ]; then
    printf '%s\n' 'Select both backup folders in Codex Restore first.' >&2
    exit 1
  fi
  CODEX_RESTORE_LOCAL="${local_folder%/MCP-Wiederherstellung}" \
  CODEX_RESTORE_CLOUD="${second_folder%/MCP-Wiederherstellung}" \
  python3 Scripts/alle-codex-mcp-backups.py
)
```

Each time you run this command, it reads both folder selections saved by Codex Restore and passes them to the backup script. If you change a folder in the app, the next run uses the new location. You can close the app before running the command. If either selection is missing, the command stops before starting a backup.

To specify folders directly, replace both example paths below with the full paths to your prepared backup folders. Each folder should contain `MCP-Wiederherstellung`.

```sh
CODEX_RESTORE_LOCAL='/path/to/local backup folder' \
CODEX_RESTORE_CLOUD='/path/to/second backup folder' \
python3 Scripts/alle-codex-mcp-backups.py
```

For a local-only backup, use `CODEX_RESTORE_CLOUD=''`. To check the prerequisites without starting a backup, add `--check` after the script name. The script uses standard paths relative to your home folder to locate the Codex configuration, MCP configuration and shared server locator.
