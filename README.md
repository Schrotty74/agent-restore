# Agent Restore

[Deutsch](README.de.md) · [Changelog](CHANGELOG.md) · [Build from source](BUILD.md) · [Run a backup from Terminal](BUILD.md#run-a-backup-from-terminal)

Agent Restore (formerly Codex Restore) backs up and restores AI tool settings and local chats on Apple silicon Macs. It also works with four supported MCP servers.

The bundle identifier (`io.github.schrotty74.codexrestore`) stays the same so existing preferences and backup folders carry over.

[Agent Restore 1.3](https://github.com/Schrotty74/agent-restore/releases/tag/v1.3) adds Antigravity and Claude support alongside Codex and MCPs. The [previous 1.2 release](https://github.com/Schrotty74/agent-restore/releases/tag/v1.2) is still called Codex Restore and supports Codex and MCPs.

## Features

- **Setup backups:** Save settings, skills, plugins, and local MCP configurations for Codex, Google Antigravity, and Claude Desktop and Claude Code. Each provider gets its own ZIP.
- **Selective restore with preview:** Open a backup and let Agent Restore identify the provider. Restore a file, skill, plugin, or the entire setup. Before replacing anything, a file-level preview shows new, changed, unchanged, locally newer, and local-only files while checking archive paths and symlinks. Existing files are saved first, and **Aufräumen …** moves old safety copies to the Trash in the background.
- **Backup verification & notifications:** **Sicherung prüfen** restores the newest AI setup backups into a temporary folder to verify completeness, and macOS notifications report when a backup or check finishes or stops.
- **Local chat backups:** Back up a single chat, a multi-selected set, or a batch from Codex, Google Antigravity, or Claude Code. All three providers separate active and archived chats, and you can include a readable Markdown copy.
- **Single-chat restore:** Restore a local chat without overwriting an existing chat with the same ID. Claude.ai cloud chats are not included.
- **Backup destinations:** Pick a local folder and, optionally, a second destination. New copies are compared by SHA-256 before older backups are rotated.
- **MCP recovery & Codex Monitor:** Back up or launch the recovery tools for Apple Mail, PhotoCraft, WordCraft, and Pixelmator Pro using an existing MCP setup, and install the bundled **Codex Monitor** helper from its own tab.

## Install

Download the DMG from [Releases](https://github.com/Schrotty74/agent-restore/releases), open it, and drag **Agent Restore** onto the **Applications** link. The ZIP contains the same app. It runs on Apple silicon Macs with macOS 14 or later. The backup and restore scripts require Python 3.10 or later. Because the app is ad hoc-signed and not notarized, Gatekeeper may ask you to approve the first launch in **System Settings → Privacy & Security**.

The app and its restore scripts currently display German text. The labels below explain what to look for.

## Back up your setup

Open the **KI & MCPs** tab for setup backups.

1. Click **Lokale Sicherung** and select your backup folder. If you want to back up MCP servers, the folder must contain `MCP-Wiederherstellung`. For a second copy, click **Zweite Sicherung** and choose another folder, for example in iCloud Drive. Use the × beside it to return to local-only backups.
2. Select which items to include using the **Codex**, **Antigravity**, **Claude**, and **MCPs** checkboxes.
3. Click **Backup starten**. When **MCPs** is enabled, unlock the encrypted Apple Mail image with its password and approve any Keychain prompts. Backups without MCPs skip the password prompt.
4. Track progress and results in the main window. With two folders selected, the script compares all new files by SHA-256 before rotating older backups. Each destination keeps the two most recent ZIPs per provider and one previous generation of each MCP backup.

| Backup | Archive / Contents |
| --- | --- |
| Codex | `codex sicherung <date>.zip`: skills, plugins, settings, instructions, hooks, and the skill lock file. Unencrypted; may contain sensitive configuration. |
| Google Antigravity | `antigravity sicherung <date>.zip`: `.gemini/GEMINI.md`, `config.json`, `mcp_config.json`, existing hooks/rules/projects/sidecars, skills, and plugins. Cookies, tokens, and caches (`~/Library/Application Support/Antigravity/`, `~/.gemini/antigravity/cache/`, `node_modules`) are excluded. Unencrypted. |
| Claude | `claude sicherung <date>.zip`: `claude_desktop_config.json`, `plugin-list`, the Desktop skills plugin, existing `.claude` settings, skills, agents, commands, plugins, hooks, project memory and scheduled task texts, and sanitized MCP server entries. Cookies, Local Storage, and caches are excluded. Unencrypted. |
| [Apple Mail MCP](https://github.com/Schrotty74/apple-mail-mcp) | Server, Mail MCP configuration, and referenced credentials in a password-protected disk image. |
| PhotoCraft and WordCraft | The respective server and app. |
| Pixelmator Pro MCP | The MCP server. Install Pixelmator Pro separately. |

The MCP servers themselves are stored once under `MCP-Wiederherstellung`, while each provider's MCP configuration is backed up inside that provider's ZIP.

For Antigravity and Claude backups without MCPs, an empty backup folder works right away. For Codex and MCP backups, the run refreshes an established layout: each selected destination needs the four MCP recovery folders, their launchers, and current archives (when MCPs are enabled); the first destination also needs a compatible encrypted Mail image and, when Codex is selected, an existing Codex ZIP. See [creating the first backup layout](BUILD.md#first-time-backup-layout-without-existing-archives) and [recovery instructions](MCP-Wiederherstellung/MCP-Server-Ort.md).

## Restore

- **KI-Wiederherstellung** opens a ZIP from Codex, Google Antigravity, or Claude. The app detects the provider automatically. Restore a single file, skill, or plugin, or restore all included items. Before replacing anything, the confirmation lists how many files are new, changed, unchanged, newer on the Mac, or only on the Mac, and rejects unsafe paths and symlinks. For Antigravity backups, skills bundled inside plugins (such as `Migrated Codex Settings`, `Firebase`, or `Google Calendar`) appear individually under **Skills**. Existing files and folders are saved before replacement, and **Aufräumen …** moves earlier safety copies to the Trash in the background.
- **Sicherung prüfen** tests the newest AI setup ZIPs by restoring them into an isolated temporary folder and reporting whether all required files are intact.
- Codex, Antigravity and Claude backups record existing Xcode links to the English and German Humanizer skills. **Alles wiederherstellen** recreates those links when the corresponding skills are restored.
- **MCP-Wiederherstellung** opens the chosen restore launcher in Terminal, looking in the first selected backup folder and then the second. Keep each launcher beside its archive and helper files. Consult the [MCP recovery guides](MCP-Wiederherstellung/MCP-Server-Ort.md) for requirements such as Node.js, Xcode Command Line Tools, Mail sign-in, and macOS permissions.
- **MCP-Server-Ort ändern …** opens the installed helper to select a different shared server folder. Restart the AI apps afterward.
- **Codex Monitor** can be installed directly from its own tab and is included in Codex backups when present in your user Applications folder.

On a new Mac, transfer your backup folders separately and select their new locations in the app. You can open an existing ZIP without setting backup destinations. The release contains only the app and its scripts; archives, credentials, and local settings stay with you.

## Back up and restore local chats

On the **Chats** tab, click **Chats sichern …**, pick **Codex**, **Antigravity**, or **Claude**, and back up one chat, several selected chats, or use **Sammelsicherung** for a full batch. **Markdown-Lesekopie mitsichern** adds a readable copy.

- **Codex:** Keeps the original session file (`.jsonl` or `.jsonl.zst`). Active and archived chats can be backed up separately.
- **Google Antigravity:** Backs up `conversation.db` consistently via SQLite backup (including WAL data and an integrity check), along with existing `annotations.pbtxt`, `brain/` (screenshots, artifacts, logs), and a manifest. Active and archived chats can be backed up separately. `conversation_summaries.db` is left untouched; Antigravity rebuilds the sidebar entry on restart.
- **Claude:** Backs up local Claude Code sessions (`.jsonl`) along with their sidecar folder, Claude Desktop `local_*.json` metadata, and optional `scratch-workspaces`. Active and archived chats can be backed up separately. Standard Claude.ai web/cloud chats are not stored locally and are not included.

Click **Chat wiederherstellen …** and choose a single chat's backup folder or session file. Agent Restore detects Codex, Antigravity, and Claude automatically and keeps any existing chat with the same ID. A restored Codex chat can be opened directly in Codex; for Antigravity, restart the app to see the chat in the sidebar.

## Current test status

- **Codex:** Setup backups, restores, and single-chat restoration have been tested.
- **Google Antigravity:** Configuration backups (including SHA-256 verification and plugin skills) plus backing up, deleting, and restoring a test chat (visible after restart) have been tested.
- **Claude:** Setup backups and local chat backups and restores have been tested live, in addition to automated tests in an isolated environment.
- **Fresh Mac:** A full restore on a freshly configured Mac remains to be tested.

The **Darstellung** menu offers System, Glass, Elfenbein (Ivory), and Herbst (Autumn). Liquid Glass controls require macOS 26 or later. On macOS 27, the native glass buttons respond to mouse interaction.

## License

[GNU GPL v3.0](LICENSE)
