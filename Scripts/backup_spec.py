"""Shared provider paths and archive constants for backup and restore scripts."""
import json

CODEX_ITEMS = [
    '.codex/skills',
    '.codex/plugins',
    '.codex/config.toml',
    '.codex/AGENTS.md',
    '.codex/hooks.json',
    '.agents/.skill-lock.json',
]
CODEX_OPTIONAL_ITEMS = [
    '.agents/skills',
]
CODEX_FILES = {
    '.codex/AGENTS.md': 'AGENTS.md',
    '.codex/config.toml': 'config.toml',
    '.codex/hooks.json': 'hooks.json',
    '.agents/.skill-lock.json': 'Skill-Sperrdatei',
}

ANTIGRAVITY_ITEMS = [
    '.gemini/GEMINI.md',
    '.gemini/config/config.json',
    '.gemini/config/mcp_config.json',
    '.gemini/config/hooks.json',
    '.gemini/config/skills.json',
    '.gemini/config/plugins.json',
    '.gemini/config/skills',
    '.gemini/config/rules',
    '.gemini/config/plugins',
    '.gemini/config/projects',
    '.gemini/config/sidecars',
]
ANTIGRAVITY_FILES = {
    '.gemini/GEMINI.md': 'GEMINI.md',
    '.gemini/config/config.json': 'config.json',
    '.gemini/config/mcp_config.json': 'mcp_config.json',
    '.gemini/config/hooks.json': 'hooks.json',
    '.gemini/config/skills.json': 'skills.json',
    '.gemini/config/plugins.json': 'plugins.json',
    '.gemini/config/rules': 'Regeln',
    '.gemini/config/projects': 'Projekte',
    '.gemini/config/sidecars': 'Sidecars',
}

CLAUDE_DESKTOP_SKILLS_PLUGIN = 'Library/Application Support/Claude/local-agent-mode-sessions/skills-plugin'
CLAUDE_MCP_BACKUP = '.claude/mcp-servers-backup.json'
CLAUDE_PROJECTS_ROOT = '.claude/projects'
PONYTAIL_CONFIG = '.config/ponytail/config.json'
CLAUDE_SCHEDULED_TASKS = '.claude/scheduled-tasks'
HUMANIZER_UPLOADS = 'Library/Application Support/humanizer-cloud-update'
# Restored file by file: newer or local-only files stay.
MERGED_ITEMS = (CLAUDE_SCHEDULED_TASKS, HUMANIZER_UPLOADS)
CLAUDE_ITEMS = [
    'Library/Application Support/Claude/claude_desktop_config.json',
    'Library/Application Support/Claude/plugin-list',
    CLAUDE_DESKTOP_SKILLS_PLUGIN,
    '.claude/CLAUDE.md',
    '.claude/settings.json',
    '.claude/settings.local.json',
    '.claude/keybindings.json',
    '.claude/rules',
    '.claude/skills',
    '.claude/agents',
    '.claude/commands',
    '.claude/plugins',
    '.claude/hooks',
    '.claude/file-history',
    '.claude/agent-memory',
    '.claude/output-styles',
    '.claude/workflows',
    '.claude/plans',
    CLAUDE_SCHEDULED_TASKS,
    HUMANIZER_UPLOADS,
]
CLAUDE_FILES = {
    'Library/Application Support/Claude/claude_desktop_config.json': 'Claude Desktop MCP & Config',
    'Library/Application Support/Claude/plugin-list': 'Claude Desktop Plugins',
    '.claude/CLAUDE.md': 'CLAUDE.md',
    '.claude/settings.json': 'settings.json',
    '.claude/settings.local.json': 'settings.local.json',
    '.claude/keybindings.json': 'Tastenkürzel',
    '.claude/rules': 'Regeln',
    CLAUDE_MCP_BACKUP: 'Claude Code MCP-Server',
    '.claude/hooks': 'Hooks',
    '.claude/agents': 'Agents',
    '.claude/commands': 'Commands',
    '.claude/file-history': 'Dateiverlauf (file-history)',
    '.claude/agent-memory': 'Agent-Memory',
    '.claude/output-styles': 'Output-Styles',
    '.claude/workflows': 'Workflows',
    '.claude/plans': 'Pläne',
    CLAUDE_SCHEDULED_TASKS: 'Geplante Aufgaben (Texte)',
    HUMANIZER_UPLOADS: 'Humanizer-Cloud-Merkdatei',
}

PROVIDER_SPECS = {
    'antigravity': {
        'label': 'Google Antigravity',
        'prefix': 'antigravity sicherung',
        'root': 'antigravity sicherung',
        'items': ANTIGRAVITY_ITEMS,
        'markers': ('.gemini/',),
    },
    'claude': {
        'label': 'Claude',
        'prefix': 'claude sicherung',
        'root': 'claude sicherung',
        'items': CLAUDE_ITEMS,
        'markers': ('.claude/', 'Library/Application Support/Claude/', '.claude.json'),
    },
}

ALL_PROVIDERS = ('codex', 'antigravity', 'claude')
MONITOR_APP = 'Applications/Codex Monitor.app'
LEGACY_MONITOR_PLIST = 'Library/LaunchAgents/com.kevinke.codex-monitor.plist'
XCODE_SKILLS = 'Library/Developer/Xcode/CodingAssistant/codex/skills'
XCODE_SKILL_DIRS = (
    'Library/Developer/Xcode/CodingAssistant/codex/skills',
    'Library/Developer/Xcode/CodingAssistant/claude/skills',
    'Library/Developer/Xcode/CodingAssistant/gemini/.gemini/skills',
)
XCODE_LINKS_FILE = 'xcode-skill-links.json'
XCODE_HUMANIZER_NAMES = ('humanizer', 'humanizer-de')


def installed_plugins(archive, root):
    try:
        item = archive.getinfo(root + '.claude/plugins/installed_plugins.json')
        if item.file_size > 1024 * 1024:
            return []
        plugins = json.loads(archive.read(item))['plugins']
        names = {name.split('@')[0] for name in plugins}
        return sorted(n for n in names if n and len(n) <= 100 and n.isprintable())
    except (KeyError, TypeError, ValueError, AttributeError):
        return []


def ponytail_installed(archive, root):
    return 'ponytail' in installed_plugins(archive, root)
