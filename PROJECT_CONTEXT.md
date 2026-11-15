# Project context

Codex Restore is a SwiftUI interface for an existing macOS backup and recovery workflow. The app starts the two bundled Python scripts and opens the MCP launchers from the selected recovery folder. Each backup location is set in the app and stored in local preferences. The shared MCP server directory is resolved by the existing MCP start helper.

The repository contains the UI, icon sources, scripts, and recovery instructions. Backup archives and machine-specific configuration belong in the user's chosen backup folders. The release bundles the app and the helpers it needs to launch the workflows.
