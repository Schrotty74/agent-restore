# Changelog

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
