# Next steps

- Verify a complete backup and recovery on a freshly configured Mac using test archives.
- Document how to create the first compatible backup layout without a preexisting set of archives.
- Check that a new Codex ZIP omits the Codex Monitor plugin cache after the local cache directory has been removed.
- Test Claude configuration and local Claude Code chat backup/restore live once an active subscription is available, including checking whether Claude Desktop sessions (`claude-code-sessions`) expose an archive flag.
- Prepare and publish the final `1.3` release on GitHub once approved.
- Include the local empty-directory restore fix (`Scripts/codex-einzeln-wiederherstellen.py`, commit `a772ece`) in the next build and release (not yet pushed or built).
