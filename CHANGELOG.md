# Changelog

## Unreleased

- Keep the setup restore window compact and let its list use the free space, so short lists no longer show a scrollbar.
- Show one Claude plugins entry with the installed plugin names in the restore list instead of the internal files of `~/.claude/plugins`.
- Leave empty Claude memory folders out of backups and hide them in the restore list.
- Include `~/.claude/scheduled-tasks` and the humanizer upload record (`~/Library/Application Support/humanizer-cloud-update`) in Claude setup backups. Restoring keeps newer and local-only files and reminds you to set up the scheduled tasks again.
- Include `~/.config/ponytail/config.json` in Claude setup backups and restore it when the backup has the ponytail plugin installed.
- Restore the saved `gmail.json` from the encrypted Mail backup on a new Mac.
- Fix restoring backups that contain empty folders.
- Fix the Mail recovery aborting on file names that end in a carriage return (Finder `Icon` files).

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
