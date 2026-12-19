# Codex Restore

[Deutsch](README.de.md) · [Changelog](CHANGELOG.md) · [Build from source](BUILD.md) · [Run a backup from Terminal](BUILD.md#run-a-backup-from-terminal)

Codex Restore is a macOS app for backing up and rebuilding an existing Codex and MCP setup. It saves backups to a local folder you select and can keep a second copy, restores Codex configuration from a ZIP, and opens the restore tools for four supported MCP servers.

## Install

Download the DMG from [Releases](https://github.com/Schrotty74/codex-restore/releases), open it, and drag **Codex Restore** onto the **Applications** link. The ZIP contains the same app. Version 1.2 runs on Apple silicon Macs with macOS 14 or later. Codex and MCP backups and Codex ZIP restoration require Python 3.10 or later. The app is signed ad hoc and is not notarized. Gatekeeper may ask you to approve the first launch in **System Settings → Privacy & Security**.

The app and its restore scripts currently display German text. The English labels below explain what to look for.

## Back up your setup

Open the **Codex & MCPs** tab for setup backups.

1. Click **Lokale Sicherung** and select the existing folder that contains `MCP-Wiederherstellung`. For a second copy, click **Zweite Sicherung** and choose a different prepared folder, for example in iCloud Drive. Use the × beside that folder to return to local-only backups.
2. Click **Backup starten**. Unlock the encrypted Apple Mail image with its password and approve any Keychain prompts.
3. Check the progress and result in the main window. When you select a second folder, the script compares the new copies by SHA-256 before rotating existing backups. It keeps the two most recent recognized Codex ZIPs and one previous generation of each MCP backup per destination.

A backup run refreshes an established layout. Each selected destination needs the four MCP recovery folders, their launchers and current archives. The first destination also needs an existing Codex ZIP and a compatible encrypted Mail image. The app uses the configured MCP server directory and standard Codex and Mail MCP configuration locations in your home folder. The existing workflow expects the Codex configuration files and the PhotoCraft and WordCraft apps. See the [build and setup notes](BUILD.md) and [recovery instructions](MCP-Wiederherstellung/MCP-Server-Ort.md).

| Backup | What's included |
| --- | --- |
| Codex | Skills, plugins, settings, instructions, hooks, and the skill lock file. The ZIP is unencrypted and may contain sensitive configuration. |
| [Apple Mail MCP](https://github.com/Schrotty74/apple-mail-mcp) | Server, Mail MCP configuration, and referenced credentials in a password-protected disk image. |
| PhotoCraft and WordCraft | The respective server and app. |
| Pixelmator Pro MCP | The MCP server. Install Pixelmator Pro separately. |

## Restore

New backups record the configured Xcode links for the English and German Humanizer skills. **Alles wiederherstellen** recreates those links for your current Mac without downloading the skills again. This applies to backups created with a version that records the links.

If Codex Monitor is installed in your home folder’s Applications directory, the Codex ZIP includes the background app. The **Codex Monitor** tab lets you install the bundled app and register it with macOS without selecting a ZIP. If the selected backup includes the background app, tick the checkbox to include it when you use **Wiederherstellen …** in the **Gesamtes Backup** row. If macOS asks for approval, enable **Codex Monitor** under **System Settings → General → Login Items & Extensions → App Background Activity**.

- **Codex wiederherstellen** opens an existing Codex ZIP. Choose a file, skill, or plugin, or restore the complete supported set. The app writes the selected items back to their standard locations in your home folder and saves existing items before replacing them.
- **MCP-Wiederherstellung** opens the chosen restore launcher in Terminal. The app looks in the first selected backup folder and then the second. Keep each launcher beside its archive and companion files. Consult the [MCP recovery guides](MCP-Wiederherstellung/MCP-Server-Ort.md) for requirements such as Node.js, Xcode Command Line Tools, Mail sign-in and macOS permissions.
- **MCP-Server-Ort ändern …** opens the installed MCP helper to select a different shared server folder. Restart Codex after changing it.

On a new Mac, transfer your backup folders separately and select their new locations in the app. You can open an existing Codex ZIP without setting the backup destinations. The release contains the app and its helper scripts. Your archives, Mail credentials and local settings stay with you. A full restore on a new Mac has yet to be tested end to end.

The **Darstellung** menu offers System, Glass, Elfenbein (Ivory), and Herbst (Autumn). Liquid Glass controls require macOS 26 or later. On macOS 27, the native glass buttons respond to mouse interaction.

## Back up and restore local Codex chats

On the **Chats** tab, choose **Chats sichern …** to select a local chat. Use **Sammelsicherung** to back up all active chats or all archived chats at once. Each backup keeps the original session file, which can include private conversation data. **Markdown-Lesekopie mitsichern** adds a readable copy.

Choose **Chat wiederherstellen …** and select an individual chat’s backup folder or its `.jsonl` or `.jsonl.zst` session file. The app restores the session locally and opens it in Codex if available. A session with the same ID is kept as it is.

## License

[GNU GPL v3.0](LICENSE)
