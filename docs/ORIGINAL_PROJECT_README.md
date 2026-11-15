# Original project layout

Codex Restore started as the local Codex Backup app. Its SwiftUI source, icons, backup scripts, and four MCP recovery workflows are the basis of this repository.

The old app used two predefined backup locations and looked for local helpers beside its app bundle. Codex Restore bundles its app helpers and lets the user select backup folders. The MCP launchers stay with the relevant backup archives.
