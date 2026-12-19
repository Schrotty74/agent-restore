# Project context

Codex Restore is a SwiftUI interface for an existing macOS backup and recovery workflow. The app starts the two bundled Python scripts and opens the MCP launchers from the selected recovery folder. Each backup location is set in the app and stored in local preferences. The shared MCP server directory is resolved by the existing MCP start helper.

The repository contains the UI, icon sources, scripts, and recovery instructions. Backup archives and machine-specific configuration belong in the user's chosen backup folders. The release bundles the app and the helpers it needs to launch the workflows.

The published [Codex Restore 1.2 release](https://github.com/Schrotty74/codex-restore/releases/tag/v1.2) is tagged `v1.2`. Documentation updates can follow on `main`.

The Chats tab can back up one local Codex chat, all active chats, or all archived chats. Backups keep the original session file and can include a Markdown copy. To restore a single chat, select its backup folder or its `.jsonl` or `.jsonl.zst` file. Codex Restore can open the restored chat in Codex and preserves any existing session with the same ID.

Single-chat restoration was confirmed through the app. A complete backup and recovery on a freshly configured Mac remains to be tested.

The full Codex backup can include Codex Monitor when it is installed in the user's Applications folder. The app also bundles the Monitor helper for installation from its own tab.
