# Project context

Agent Restore (formerly Codex Restore) is a SwiftUI interface for a macOS backup and recovery workflow covering **Codex**, **Google Antigravity**, **Claude (Desktop & Claude Code)**, and four shared MCP servers. The app launches three bundled Python scripts (`alle-codex-mcp-backups.py`, `codex-einzeln-wiederherstellen.py`, and `ai-chat-helper.py`) and opens MCP launchers from the selected recovery folder. Preferences are stored under the preserved bundle identifier `io.github.schrotty74.codexrestore`.

The repository is hosted at [github.com/Schrotty74/agent-restore](https://github.com/Schrotty74/agent-restore) and contains the UI, icon sources, scripts, and recovery instructions. Backup archives and machine-specific configuration belong in the user's chosen backup folders.

The latest stable release is [v1.2](https://github.com/Schrotty74/agent-restore/releases/tag/v1.2) (under the previous name Codex Restore). Beta [v1.3-beta.2](https://github.com/Schrotty74/agent-restore/releases/tag/v1.3-beta.2) (build 5) is published as the latest GitHub pre-release with rollback hardening for Antigravity chat restore, full-path encoding for loose Claude sessions, multi-AI Xcode Humanizer symlink support, and Terminal launcher preference syncing.

- **Setup backups (`KI & MCPs` tab):** Separate checkboxes select Codex, Antigravity, Claude, and MCPs. Each provider writes its own ZIP (`codex sicherung`, `antigravity sicherung`, `claude sicherung`). Cookies, tokens, and caches are excluded.
- **Restore (`KI-Wiederherstellung`):** Detects Codex, Antigravity, and Claude ZIPs automatically. For Antigravity, skills inside plugins are listed individually under **Skills**.
- **Chats (`Chats` tab):** Supports single and batch backups plus duplicate-safe restores for Codex (`.jsonl` / `.jsonl.zst`), Google Antigravity (WAL-safe SQLite `conversation.db` backup plus `annotations.pbtxt` and `brain/`), and local Claude Code `.jsonl` sessions.
- **Test status:** Codex backups/restores and single-chat restore are tested. Antigravity setup backup (with SHA-256 verification and plugin skills) and chat backup/delete/restore (reappearing in Antigravity after restart) are tested. Claude is covered by isolated automated tests only (no active subscription for live testing). A full restore on a freshly configured Mac remains to be tested.
- **Codex Monitor:** Included in Codex backups when installed in the user's Applications folder and bundled as a helper for installation from its own tab.
