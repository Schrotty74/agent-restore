# Changelog

## 1.3

First stable release under the name **Agent Restore** (keeping bundle identifier `io.github.schrotty74.codexrestore`), consolidating `1.3-beta.1` through `1.3-beta.7`:

- **Multi-AI setup backups and restores:** Back up and selectively or fully restore **Codex**, **Google Antigravity**, and **Claude (Desktop & Claude Code)** alongside the four shared MCP servers, with separate checkboxes on **KI & MCPs** (all unchecked by default for new users). Each provider writes its own ZIP with caches, cookies, and live tokens excluded, and restores save existing files before replacing them.
- **Local chat backups and duplicate-safe restores:** Back up single chats or multi-selected batches (with active and archived chats separated and optional Markdown copies) for Codex (`.jsonl` / `.jsonl.zst`), Google Antigravity (WAL-safe SQLite `conversation.db`, `annotations.pbtxt`, `brain/`), and Claude Code (`.jsonl`, sidecar directory, Desktop `local_*.json`, optional `scratch-workspaces`).
- **Verification and safety:** Added sandboxed **Sicherung prüfen** backup verification, file-level restore previews with path and symlink validation, background safety-copy cleanup (**Aufräumen …**), completion notifications, locked restore controls during active previews/restores, and bytecode-free execution (`python3 -B`) inside the signed app bundle.
- **CLI and documentation:** Synced the Terminal launcher (`Alle Codex- und MCP-Backups.command`) with app provider checkboxes, shared provider specs in `Scripts/backup_spec.py`, added automated unit tests (`Scripts/test_scripts.py`), and documented creating a first-time backup layout in `BUILD.md`.

## 1.3-beta.7

- Prevent bundled Python scripts from writing `__pycache__` files inside the signed app bundle (`python3 -B` in the app and launcher, `sys.dont_write_bytecode = True` in bundled scripts, and clearing `Scripts/__pycache__` before signing in `build-release.sh`).
- Lock the category picker and item list in the restore window while a preview or restore action is running so the selection cannot change before the confirmation alert appears.

## 1.3-beta.6

- **Sicherung prüfen** restores the newest AI setup backups into a temporary folder and reports whether they are complete.
- Before restoring, the confirmation shows how many files are new, changed, unchanged, newer on the Mac, or only on the Mac, and rejects unsafe archive paths and symlinks during preview.
- **Aufräumen …** in the restore window moves old safety copies from earlier restores to the Trash in the background after asking.
- The app posts a notification when a backup or check finishes or stops.
- Several chats can be selected and backed up at once.
- New users start with Codex, Antigravity, Claude, and MCPs all unchecked for backup.

## 1.3-beta.5

- Claude setup backups now include the texts of scheduled tasks (`~/.claude/scheduled-tasks`) and the Humanizer upload record (`~/Library/Application Support/humanizer-cloud-update`). Restoring them keeps newer files and files that exist only on the Mac. Schedules are not stored in these folders, so the app reminds you to set up the tasks again.
- Claude setup backups include `~/.config/ponytail/config.json`. It is restored when the backup has the ponytail plugin installed.
- The restore list shows one entry for Claude plugins, with their names, instead of the internal files of `~/.claude/plugins`.
- Empty Claude memory folders are no longer backed up or listed.
- The setup restore window stays compact, and short lists no longer show a scrollbar.
- The chat restore dialog is narrower and says only once that a chat already exists.
- Fixed: restoring a backup with empty folders failed.
- Fixed: the saved `gmail.json` from the encrypted Mail backup was not restored on a new Mac.
- Fixed: Mail recovery stopped on file names ending in a carriage return, such as Finder `Icon` files.

## 1.3-beta.4

- Exclude Claude `subagents/` and `tool-results/` `.jsonl` files from the chat list so subagent transcripts no longer replace main chats.
- Include each Claude chat's sidecar directory (`<session-id>/` with `subagents/`, `tool-results/`, and `custom-title.json`), its Claude Desktop `local_*.json` session record, and any `scratch-workspaces` working directory in chat backups, and restore them without overwriting existing files. Warn when a restored chat's original project folder does not exist on the target Mac.
- Split Claude chats into **Aktive Chats** and **Archivierte Chats** (with separate batch backups and newest-first sorting) using `isArchived` and titles from Claude Desktop `local_*.json` records.
- Remove raw `~/.claude.json` and `Library/Application Support/Claude/config.json` (which contains live OAuth token caches) from Claude setup backups. Export sanitized `mcpServers` as `.claude/mcp-servers-backup.json` and merge them into an existing `~/.claude.json` on restore without overwriting active login data.
- Include `~/.claude/projects/*/memory`, `~/.claude/rules`, `~/.claude/keybindings.json`, optional Claude folders (`file-history`, `agent-memory`, `output-styles`, `workflows`, `plans`), scripts referenced by `statusLine` and `hooks` in `~/.claude/settings.json`, and optional Codex `~/.agents/skills` in setup backups and restores.

## 1.3-beta.3

- Split Google Antigravity chats into **Aktive Chats** and **Archivierte Chats** (including separate batch backups) by reading `archived:true` from `annotations/*.pbtxt`.
- Apply the selected app theme (System, Glass, Ivory, or Autumn) to **KI-Chats sichern** and **KI-Chat wiederherstellen**, matching the main and setup-restore windows.
- Show the latest modification date for Codex chats instead of older `session_index.jsonl` timestamps, and keep the source modification date when unpacking `.jsonl.zst` chat backups.
- Normalize internal symlinks inside backed-up directories (such as Codex plugin `latest` links) to relative paths during backup, and allow validated internal symlinks (plus legacy absolute internal links from older archives) during restore while continuing to block escaping symlinks and path traversal.
- Keep enabled providers active in the Terminal launcher (`Alle Codex- und MCP-Backups.command`) when only individual checkboxes were changed in the app, and write all provider checkboxes explicitly when toggled.
- Fix potential stdout/stderr pipe blocking in `AIChatStore`, batch multi-chat Antigravity and Claude backups into a single Python run, speed up Codex single-chat duplicate checks, and replace per-call `ISO8601DateFormatter` allocations with `Date.ISO8601FormatStyle`.
- Harden the bundled MCP recovery templates (`MCP.PixelmatorPro/Wiederherstellen.command` and `MCP.AppleMail/wiederherstellen.mjs`), share provider path lists through `Scripts/backup_spec.py`, split `CodexBackup.swift` by responsibility, and add isolated unit tests in `Scripts/test_scripts.py`.

## 1.3-beta.2

- Roll back partially restored Antigravity chat files (`annotations.pbtxt`, `brain/`) if copying fails before `conversation.db` is placed, so retries do not falsely report the chat as already present.
- Encode full `cwd` project paths when restoring loose Claude `.jsonl` sessions without a manifest, and read sibling `claude-chat-backup.json` manifests when a `.jsonl` inside a backup folder is selected.
- Extend Xcode Humanizer symlink backup and restoration to Google Antigravity (including plugin skills) and Claude while keeping existing Codex archives backward-compatible.
- Sync the Terminal launcher (`Alle Codex- und MCP-Backups.command`) with the app's provider and MCP checkboxes, support MCP-only runs with empty `CODEX_RESTORE_PROVIDERS`, and fix the remaining "Codex Restore" label in the Codex Monitor error message.

## 1.3-beta.1

- Renamed the app to **Agent Restore** while keeping the bundle identifier (`io.github.schrotty74.codexrestore`) so existing preferences and backup folders remain intact.
- Added multi-AI backup and selective/full restore support for **Google Antigravity** and **Claude (Desktop & Claude Code)** alongside Codex. Each provider gets its own ZIP (`codex sicherung`, `antigravity sicherung`, `claude sicherung`) with caches and secrets excluded.
- Added **Codex**, **Antigravity**, **Claude**, and **MCPs** checkboxes on the **KI & MCPs** tab. Backups without MCPs skip the encrypted Mail password prompt.
- Added Antigravity plugin-skill detection so skills bundled inside plugins (such as `Migrated Codex Settings`, `Firebase`, and `Google Calendar`) appear individually under **Skills** during restore.
- Added `ai-chat-helper.py` to list, back up, and restore local **Google Antigravity** chats (WAL-safe SQLite backup with integrity check, `annotations.pbtxt`, `brain/`, optional Markdown) and local **Claude Code** `.jsonl` chats, with duplicate protection.
- Updated the restore window's item list to match app themes, size cleanly for short lists, scroll smoothly for long lists, and truncate long labels with tooltips.
- Updated window titles to match multi-AI usage (**KI-Sicherung wiederherstellen**, **KI-Chats sichern**, **KI-Chat wiederherstellen**).
- Updated the Terminal launcher to also locate `Agent Restore.app` in `/Applications` (with fallback to `Codex Restore.app`).

## 1.2

- Back up one local Codex chat, all active chats, or all archived chats. Keep the original session file and optionally add a Markdown copy.
- Restore a single chat from its backup folder or session file, including Zstandard-compressed sessions. Open it in Codex after restoration.
- Put Codex and MCP actions on their own tab and group chat actions on the **Chats** tab. The main window fits the content of the selected tab.

## 1.1

- Use native SwiftUI Liquid Glass buttons in the main action area and the Codex restore window. Use standard buttons when Reduce Transparency is enabled.
- Include the Codex Monitor background app in new backups when installed. Restore it separately or include it in a full Codex restore.
- Save and recreate Xcode’s links to the English and German Humanizer skills when those links are configured.
- Read the app’s saved backup destinations when running the Terminal launcher. The second destination remains optional.

## 1.0

- Initial release of Codex Restore for Apple silicon Macs.
- Refresh Codex and MCP backups in a selected local folder. If a second destination is configured, verify the copy before rotating older backups.
- Show when the app starts reading Mail credentials from Keychain after the backup password prompt closes.
- Restore individual Codex files, skills, and plugins, or restore the complete supported set from a Codex ZIP.
- Open recovery launchers for Apple Mail, PhotoCraft, WordCraft, and Pixelmator Pro, and select a new shared MCP server directory.
- Choose System, Glass, Ivory, or Autumn in the German interface.
- Distribute the app as a ZIP and a DMG with an Applications link.
