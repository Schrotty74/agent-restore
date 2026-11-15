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

The command-line backup starter can use the same script independently of the app. Set `CODEX_RESTORE_LOCAL` to the full path of the local backup folder. Set `CODEX_RESTORE_CLOUD` only if you want a second copy. Use `python3 Scripts/alle-codex-mcp-backups.py --check` with the same settings to check the prerequisites without refreshing the backups. The script uses standard user-relative paths for the Codex configuration, MCP configuration and shared server locator.
