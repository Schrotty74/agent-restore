#!/usr/bin/env python3
"""List and selectively restore items from a Codex, Antigravity, or Claude configuration ZIP."""
import datetime
import json
import os
import re
import shutil
import stat
import subprocess
import sys
import tempfile
import time
import zipfile
from pathlib import Path, PurePosixPath

sys.dont_write_bytecode = True

from backup_spec import (
    ANTIGRAVITY_FILES,
    CLAUDE_DESKTOP_SKILLS_PLUGIN,
    CLAUDE_FILES,
    CLAUDE_MCP_BACKUP,
    CLAUDE_PROJECTS_ROOT,
    CLAUDE_SCHEDULED_TASKS,
    CODEX_FILES,
    LEGACY_MONITOR_PLIST,
    MERGED_ITEMS,
    MONITOR_APP,
    PONYTAIL_CONFIG,
    XCODE_HUMANIZER_NAMES,
    XCODE_LINKS_FILE,
    XCODE_SKILLS,
    XCODE_SKILL_DIRS,
    installed_plugins,
    ponytail_installed,
)
from restore_preview import preview, safety_copies

SECRET_KEY_RE = re.compile(
    r'(token|secret|api[_-]?key|access[_-]?key|private[_-]?key|password|passwd|auth|cookie|credential|bearer)',
    re.IGNORECASE,
)


def _sanitize_mcp_servers(raw_servers):
    if not isinstance(raw_servers, dict):
        return {}
    cleaned = {}
    for name, cfg in raw_servers.items():
        if not isinstance(name, str) or not isinstance(cfg, dict):
            continue
        entry = {}
        for key, value in cfg.items():
            if key in ('env', 'headers') and isinstance(value, dict):
                entry[key] = {
                    k: v for k, v in value.items()
                    if isinstance(k, str) and not SECRET_KEY_RE.search(k)
                }
            else:
                entry[key] = value
        cleaned[name] = entry
    return cleaned


def _claude_memory_entries(names, root):
    prefix = root + CLAUDE_PROJECTS_ROOT + '/'
    found = set()
    for n in names:
        if not n.startswith(prefix):
            continue
        rest = PurePosixPath(n[len(prefix):]).parts
        if len(rest) >= 2 and rest[1] == 'memory' and not rest[0].startswith('.'):
            found.add(rest[0])
    return sorted(found)


def _without_empty_memory(items, names, root):
    # Hidden in the list only: restore-all still recreates the empty folders of older backups.
    return [
        i for i in items
        if not (i['id'].startswith(CLAUDE_PROJECTS_ROOT + '/') and i['id'].endswith('/memory'))
        or any(n.startswith(root + i['id'] + '/') and not n.endswith(('/', '/.DS_Store')) for n in names)
    ]


def _claude_extra_script_entries(names, root):
    prefix = root + '.claude/'
    found = set()
    for n in names:
        if not n.startswith(prefix) or n.endswith('/'):
            continue
        rest = PurePosixPath(n[len(prefix):]).parts
        if len(rest) != 1:
            continue
        name = rest[0]
        rel = '.claude/' + name
        if name.startswith('.') or rel in CLAUDE_FILES or rel == CLAUDE_MCP_BACKUP:
            continue
        found.add(name)
    return sorted(found)


def _restore_claude_mcp_servers(z, archive_root):
    try:
        info = z.getinfo(archive_root)
    except KeyError as exc:
        raise ValueError('Bestandteil fehlt im Archiv.') from exc
    if stat.S_ISLNK(info.external_attr >> 16) or info.file_size > 5 * 1024 * 1024:
        raise ValueError('Die MCP-Konfiguration im Backup ist ungültig.')
    try:
        payload = json.loads(z.read(info))
    except ValueError as exc:
        raise ValueError('Die MCP-Konfiguration im Backup ist beschädigt.') from exc
    restored_mcps = _sanitize_mcp_servers(payload.get('mcpServers') if isinstance(payload, dict) else None)

    home = Path.home().resolve()
    dest = home / '.claude.json'
    existing = {}
    if os.path.lexists(dest):
        if dest.is_symlink() or not dest.is_file():
            raise ValueError('Die vorhandene Datei ~/.claude.json ist keine reguläre Datei.')
        try:
            loaded = json.loads(dest.read_text(encoding='utf-8'))
        except (OSError, ValueError) as exc:
            raise ValueError('Die vorhandene Datei ~/.claude.json konnte nicht gelesen werden.') from exc
        if not isinstance(loaded, dict):
            raise ValueError('Die vorhandene Datei ~/.claude.json hat ein unerwartetes Format.')
        existing = loaded

    merged = dict(existing)
    current_mcps = merged.get('mcpServers') if isinstance(merged.get('mcpServers'), dict) else {}
    merged_mcps = dict(current_mcps)
    merged_mcps.update(restored_mcps)
    merged['mcpServers'] = merged_mcps

    with tempfile.TemporaryDirectory(prefix='.codex-restore-', dir=home) as tmp:
        stage = Path(tmp) / dest.name
        stage.write_text(json.dumps(merged, ensure_ascii=False, indent=2), encoding='utf-8')
        os.chmod(stage, 0o600)
        previous = replace_item(stage, dest)
    return {'destination': str(dest), 'previous': str(previous) if previous else None}


def _is_valid_xcode_target(provider, name, target):
    if not isinstance(target, str) or not target:
        return False
    path = PurePosixPath(target)
    if path.is_absolute() or '..' in path.parts or path.name != name:
        return False
    parts = path.parts
    if provider == 'codex':
        return parts == ('.codex', 'skills', name)
    if provider == 'antigravity':
        if parts == ('.gemini', 'config', 'skills', name):
            return True
        return (
            len(parts) == 6
            and parts[:3] == ('.gemini', 'config', 'plugins')
            and not parts[3].startswith('.')
            and parts[4:] == ('skills', name)
        )
    if provider == 'claude':
        return parts == ('.claude', 'skills', name)
    return False


def read_xcode_links(z, provider='codex', root='codex sicherung/'):
    try:
        item = z.getinfo(root + XCODE_LINKS_FILE)
    except KeyError:
        return []
    if item.file_size > 2048 or stat.S_ISLNK(item.external_attr >> 16):
        raise ValueError('Die Liste der Xcode-Verknüpfungen ist ungültig.')
    raw_links = json.loads(z.read(item))
    if not isinstance(raw_links, list) or len(raw_links) > len(XCODE_SKILL_DIRS) * 2:
        raise ValueError('Die Liste der Xcode-Verknüpfungen ist ungültig.')
    normalized = []
    seen = set()
    for entry in raw_links:
        if isinstance(entry, str):
            if provider != 'codex' or entry not in XCODE_HUMANIZER_NAMES:
                raise ValueError('Die Liste der Xcode-Verknüpfungen ist ungültig.')
            item_obj = {
                'name': entry,
                'xcodeDir': XCODE_SKILLS,
                'target': f'.codex/skills/{entry}',
            }
        elif isinstance(entry, dict):
            name = entry.get('name')
            xcode_dir = entry.get('xcodeDir')
            target = entry.get('target')
            if (
                name not in XCODE_HUMANIZER_NAMES
                or xcode_dir not in XCODE_SKILL_DIRS
                or not _is_valid_xcode_target(provider, name, target)
            ):
                raise ValueError('Die Liste der Xcode-Verknüpfungen ist ungültig.')
            item_obj = {'name': name, 'xcodeDir': xcode_dir, 'target': target}
        else:
            raise ValueError('Die Liste der Xcode-Verknüpfungen ist ungültig.')
        key = (item_obj['xcodeDir'], item_obj['name'])
        if key in seen:
            raise ValueError('Die Liste der Xcode-Verknüpfungen ist ungültig.')
        seen.add(key)
        normalized.append(item_obj)
    return normalized


def restore_xcode_links(links, completed):
    if not links:
        return
    home = Path.home().resolve()
    for entry in links:
        name = entry['name']
        directory = (home / entry['xcodeDir']).resolve()
        target = (home / entry['target']).resolve()
        if not directory.is_relative_to(home) or not target.is_relative_to(home):
            raise ValueError('Der Xcode-Skill-Ordner oder das Ziel liegt außerhalb des Benutzerordners.')
        if not (target / 'SKILL.md').is_file():
            raise ValueError(f'Der Xcode-Verknüpfung fehlt der wiederhergestellte Skill {name}.')
        directory.mkdir(parents=True, exist_ok=True)
        link = directory / name
        if link.is_symlink() and link.is_dir() and link.samefile(target):
            continue
        if os.path.lexists(link):
            raise ValueError(f'Im Xcode-Skill-Ordner ist {name} bereits vorhanden.')
        link.symlink_to(target, target_is_directory=True)
        completed.append({'destination': str(link), 'previous': None})


def install_monitor():
    # Run only the copy bundled inside Agent Restore, never code supplied by a backup ZIP.
    bundled = Path(__file__).resolve().parents[2] / 'Helpers' / Path(MONITOR_APP).name
    if not bundled.is_dir():
        raise ValueError('Diese Ausgabe von Agent Restore enthält keine Codex-Monitor-App.')
    home = Path.home().resolve()
    dest = home / MONITOR_APP
    parent = dest.parent
    if not parent.resolve().is_relative_to(home):
        raise ValueError('Der Programmeordner liegt außerhalb des Benutzerordners.')
    parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='.codex-restore-', dir=parent) as tmp:
        stage = Path(tmp) / dest.name
        subprocess.run(['/usr/bin/ditto', str(bundled), str(stage)], check=True, capture_output=True)
        subprocess.run(['/usr/bin/codesign', '--verify', '--strict', str(stage)], check=True, capture_output=True)
        previous = replace_item(stage, dest)
    return {'destination': str(dest), 'previous': str(previous) if previous else None}


def register_monitor(destination):
    executable = Path(destination) / 'Contents/MacOS/CodexMonitor'
    try:
        result = subprocess.run([str(executable), '--register'], capture_output=True, text=True, timeout=15)
        status = result.stdout.strip()
        if result.returncode == 0 and status == 'enabled':
            return 'Codex Monitor ist für die Hintergrundaktivität aktiviert.'
        if result.returncode == 0 and status == 'requiresApproval':
            return (
                'Aktiviere Codex Monitor unter Systemeinstellungen → Allgemein → '
                'Anmeldeobjekte & Erweiterungen → Hintergrundaktivität von Apps.'
            )
    except (OSError, subprocess.TimeoutExpired):
        pass
    return 'Codex Monitor wurde installiert. Die Anmeldung bei macOS ist fehlgeschlagen.'


TASKS_HINT = (
    'Claude-Aufgaben müssen neu angelegt werden. In Claude sagen: Lege aus '
    '~/.claude/scheduled-tasks/<Name>/SKILL.md wieder eine geplante Aufgabe an und frag mich nach dem Zeitplan.'
)


def _keep_newer(entries, archive_root, stage, dest):
    # shortcut: ZIP times are local time with 2 s steps; a time zone change between backup and restore can skew this.
    times = {}
    for info in entries:
        if info.is_dir() or stat.S_ISLNK(info.external_attr >> 16):
            continue
        relative = info.filename[len(archive_root):].lstrip('/')
        times[relative] = time.mktime(info.date_time + (0, 0, -1))
        os.utime(stage / relative, (times[relative], times[relative]))
    for current in dest.rglob('*'):
        if current.is_dir() and not current.is_symlink():
            continue
        relative = current.relative_to(dest).as_posix()
        if relative in times and current.lstat().st_mtime <= times[relative]:
            continue
        target = stage / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        if target.is_symlink() or target.is_file():
            target.unlink()
        shutil.copy2(current, target, follow_symlinks=False)


def replace_item(stage, dest):
    previous = None
    if os.path.lexists(dest):
        stamp = datetime.datetime.now().strftime('%Y-%m-%d-%H%M%S-%f')
        previous = dest.with_name(f'.{dest.name}.vor-wiederherstellung-{stamp}')
        os.rename(dest, previous)
    try:
        os.rename(stage, dest)
    except BaseException:
        if previous is not None:
            os.rename(previous, dest)
        raise
    return previous


def _has_entry(names, root, selection):
    archive_root = root + selection
    return any(n.rstrip('/') == archive_root or n.startswith(archive_root + '/') for n in names)


def _detect_archive(names):
    candidates = []
    for prefix in ('codex sicherung/', ''):
        if any(n.startswith(prefix + '.codex/') for n in names):
            candidates.append(('codex', prefix))
    for prefix in ('antigravity sicherung/', ''):
        if any(n == prefix + '.gemini/GEMINI.md' or n.startswith(prefix + '.gemini/') for n in names):
            candidates.append(('antigravity', prefix))
    for prefix in ('claude sicherung/', ''):
        if any(
            n == prefix + '.claude.json'
            or n.startswith(prefix + '.claude/')
            or n.startswith(prefix + 'Library/Application Support/Claude/')
            for n in names
        ):
            candidates.append(('claude', prefix))
    if len(candidates) != 1:
        raise ValueError('Das ZIP enthält keine eindeutig erkennbare Codex-, Antigravity- oder Claude-Sicherung.')
    return candidates[0]


def _resolve_safe_symlink_target(link_text, link_path, stage_resolved, selection):
    if not link_text or '\x00' in link_text:
        raise ValueError('Unsicherer Archivinhalt; Wiederherstellung abgebrochen.')
    if not os.path.isabs(link_text):
        resolved = (link_path.parent / link_text).resolve(strict=False)
        if not resolved.is_relative_to(stage_resolved) or resolved == stage_resolved:
            raise ValueError('Unsicherer Archivinhalt; Wiederherstellung abgebrochen.')
        return link_text
    # Legacy backups may contain absolute symlinks pointing inside the same backed-up directory.
    marker = f'/{selection}/'
    if marker not in link_text:
        raise ValueError('Unsicherer Archivinhalt; Wiederherstellung abgebrochen.')
    suffix = link_text.split(marker, 1)[1]
    suffix_path = PurePosixPath(suffix)
    if not suffix or suffix_path.is_absolute() or '..' in suffix_path.parts:
        raise ValueError('Unsicherer Archivinhalt; Wiederherstellung abgebrochen.')
    resolved = (stage_resolved / suffix).resolve(strict=False)
    if not resolved.is_relative_to(stage_resolved) or resolved == stage_resolved:
        raise ValueError('Unsicherer Archivinhalt; Wiederherstellung abgebrochen.')
    return os.path.relpath(resolved, link_path.parent.resolve(strict=False))


def available(z, provider='codex', root='codex sicherung/'):
    names = z.namelist()
    result = []
    if provider == 'codex':
        display_names = {}
        for info in z.infolist():
            n = info.filename
            if not n.startswith(root + '.codex/plugins/cache/') or not n.endswith('/.codex-plugin/plugin.json') or info.file_size > 100000:
                continue
            parts = PurePosixPath(n[len(root):]).parts
            if len(parts) < 7:
                continue
            try:
                manifest = json.loads(z.read(info))
                title = manifest.get('interface', {}).get('displayName')
                if isinstance(title, str) and title.strip() and len(title) <= 100 and title.isprintable():
                    display_names.setdefault((parts[3], parts[4]), set()).add(title.strip())
            except (ValueError, KeyError, TypeError):
                continue
        for p, label in CODEX_FILES.items():
            if _has_entry(names, root, p):
                result.append({'id': p, 'label': label, 'provider': 'codex', 'category': 'files'})
        if root + LEGACY_MONITOR_PLIST in names:
            result.append({'id': LEGACY_MONITOR_PLIST, 'label': 'Codex Monitor – alte Startkonfiguration', 'provider': 'codex', 'category': 'files'})
        if root + MONITOR_APP + '/Contents/Info.plist' in names:
            result.append({'id': MONITOR_APP, 'label': 'Codex Monitor – Hintergrund-App', 'provider': 'codex', 'category': 'monitor'})
        for n in names:
            if not n.startswith(root):
                continue
            p = PurePosixPath(n[len(root):])
            if len(p.parts) >= 3 and p.parts[:2] == ('.codex', 'skills'):
                name = p.parts[2]
                if not name.startswith('.') and len(p.parts) >= 4:
                    result.append({'id': '.codex/skills/' + name, 'label': 'Skill: ' + name, 'provider': 'codex', 'category': 'skills'})
            if len(p.parts) >= 3 and p.parts[:2] == ('.agents', 'skills'):
                name = p.parts[2]
                if not name.startswith('.') and len(p.parts) >= 4:
                    result.append({'id': '.agents/skills/' + name, 'label': 'Skill: ' + name + ' (.agents)', 'provider': 'codex', 'category': 'skills'})
            if len(p.parts) >= 6 and p.parts[:3] == ('.codex', 'plugins', 'cache'):
                source, name = p.parts[3:5]
                if not source.startswith('.') and not name.startswith('.'):
                    titles = display_names.get((source, name), set())
                    title = next(iter(titles)) if len(titles) == 1 else ('Unbekanntes Plugin: ' + name if name.startswith('app-') else name)
                    result.append({'id': '.codex/plugins/cache/' + source + '/' + name, 'label': 'Plugin: ' + title, 'provider': 'codex', 'category': 'plugins'})
    elif provider == 'antigravity':
        for p, label in ANTIGRAVITY_FILES.items():
            if _has_entry(names, root, p):
                result.append({'id': p, 'label': label, 'provider': 'antigravity', 'category': 'files'})
        plugin_titles = {}
        for info in z.infolist():
            n = info.filename
            if not n.startswith(root + '.gemini/config/plugins/') or not n.endswith('/plugin.json') or info.file_size > 100000:
                continue
            parts = PurePosixPath(n[len(root):]).parts
            if len(parts) == 5:
                try:
                    manifest = json.loads(z.read(info))
                    title = manifest.get('displayName') or manifest.get('name')
                    if isinstance(title, str) and title.strip() and len(title) <= 100 and title.isprintable():
                        plugin_titles[parts[3]] = title.strip()
                except (ValueError, KeyError, TypeError):
                    continue
        for n in names:
            if not n.startswith(root):
                continue
            p = PurePosixPath(n[len(root):])
            if len(p.parts) >= 4 and p.parts[:3] == ('.gemini', 'config', 'skills'):
                name = p.parts[3]
                if not name.startswith('.') and len(p.parts) >= 5:
                    result.append({'id': '.gemini/config/skills/' + name, 'label': 'Skill: ' + name, 'provider': 'antigravity', 'category': 'skills'})
            if len(p.parts) >= 4 and p.parts[:3] == ('.gemini', 'config', 'plugins'):
                name = p.parts[3]
                if not name.startswith('.'):
                    title = plugin_titles.get(name, name)
                    result.append({'id': '.gemini/config/plugins/' + name, 'label': 'Plugin: ' + title, 'provider': 'antigravity', 'category': 'plugins'})
            if len(p.parts) >= 7 and p.parts[:3] == ('.gemini', 'config', 'plugins') and p.parts[4] == 'skills':
                plugin_name, skill_name = p.parts[3], p.parts[5]
                if not plugin_name.startswith('.') and not skill_name.startswith('.'):
                    plugin_title = plugin_titles.get(plugin_name, plugin_name)
                    result.append({
                        'id': f'.gemini/config/plugins/{plugin_name}/skills/{skill_name}',
                        'label': f'Skill: {skill_name} ({plugin_title})',
                        'provider': 'antigravity',
                        'category': 'skills',
                    })
    elif provider == 'claude':
        for p, label in CLAUDE_FILES.items():
            if _has_entry(names, root, p):
                result.append({'id': p, 'label': label, 'provider': 'claude', 'category': 'files'})
        if not _has_entry(names, root, CLAUDE_MCP_BACKUP) and _has_entry(names, root, '.claude.json'):
            result.append({'id': '.claude.json', 'label': 'Claude Code MCP-Server', 'provider': 'claude', 'category': 'files'})
        if root + PONYTAIL_CONFIG in names and ponytail_installed(z, root):
            result.append({'id': PONYTAIL_CONFIG, 'label': 'Ponytail-Einstellungen', 'provider': 'claude', 'category': 'files'})
        for proj_name in _claude_memory_entries(names, root):
            result.append({
                'id': f'{CLAUDE_PROJECTS_ROOT}/{proj_name}/memory',
                'label': f'Memory: {proj_name}',
                'provider': 'claude',
                'category': 'files',
            })
        for script_name in _claude_extra_script_entries(names, root):
            result.append({
                'id': f'.claude/{script_name}',
                'label': f'Skript: {script_name}',
                'provider': 'claude',
                'category': 'files',
            })
        if _has_entry(names, root, '.claude/plugins'):
            # One entry: cache, registry and marketplaces only work together.
            plugins = ', '.join(installed_plugins(z, root))
            label = 'Claude-Plugins: ' + plugins if plugins else 'Claude-Plugins (alle)'
            result.append({'id': '.claude/plugins', 'label': label, 'provider': 'claude', 'category': 'plugins'})
        if _has_entry(names, root, CLAUDE_DESKTOP_SKILLS_PLUGIN):
            result.append({'id': CLAUDE_DESKTOP_SKILLS_PLUGIN, 'label': 'Desktop Skills-Plugin', 'provider': 'claude', 'category': 'skills'})
        for n in names:
            if not n.startswith(root):
                continue
            p = PurePosixPath(n[len(root):])
            if len(p.parts) >= 3 and p.parts[:2] == ('.claude', 'skills'):
                name = p.parts[2]
                if not name.startswith('.') and len(p.parts) >= 4:
                    result.append({'id': '.claude/skills/' + name, 'label': 'Skill: ' + name, 'provider': 'claude', 'category': 'skills'})
    seen = set()
    out = []
    for item in result:
        if item['id'] not in seen:
            seen.add(item['id'])
            out.append(item)
    return sorted(out, key=lambda x: x['label'].casefold())


def restore(z, selection, provider='codex', root='codex sicherung/', allow_group=False):
    allowed = {i['id'] for i in available(z, provider=provider, root=root)}
    if allow_group:
        if provider == 'codex':
            allowed.update({'.codex/skills', '.codex/plugins', '.agents/skills'})
        elif provider == 'antigravity':
            allowed.update({'.gemini/config/skills', '.gemini/config/plugins'})
        elif provider == 'claude':
            allowed.update({'.claude/skills', '.claude/plugins', CLAUDE_DESKTOP_SKILLS_PLUGIN})
    if selection not in allowed:
        raise ValueError('Dieser Bestandteil ist im Backup nicht verfügbar.')
    if selection == MONITOR_APP:
        return install_monitor()
    archive_root = root + selection
    if provider == 'claude' and selection in (CLAUDE_MCP_BACKUP, '.claude.json'):
        return _restore_claude_mcp_servers(z, archive_root)
    entries = [i for i in z.infolist() if i.filename.rstrip('/') == archive_root or i.filename.startswith(archive_root + '/')]
    if not entries:
        raise ValueError('Bestandteil fehlt im Archiv.')
    home = Path.home().resolve()
    dest = home.joinpath(*PurePosixPath(selection).parts)
    parent = dest.parent
    if not parent.resolve().is_relative_to(home):
        raise ValueError('Der Zielpfad liegt außerhalb des Benutzerordners.')
    parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='.codex-restore-', dir=parent) as tmp:
        stage = Path(tmp) / dest.name
        stage_resolved = stage.resolve(strict=False)
        is_dir = any(i.filename.startswith(archive_root + '/') for i in entries)
        if is_dir:
            stage.mkdir()
        seen = set()
        deferred_symlinks = []
        # Pass 1: extract directories and regular files only; defer symlinks so extraction cannot write through links.
        for info in entries:
            path = PurePosixPath(info.filename)
            if path.is_absolute() or '..' in path.parts:
                raise ValueError('Unsicherer Archivinhalt; Wiederherstellung abgebrochen.')
            is_symlink = stat.S_ISLNK(info.external_attr >> 16)
            relative = info.filename[len(archive_root):].lstrip('/')
            if not relative:
                if is_symlink:
                    raise ValueError('Unsicherer Archivinhalt; Wiederherstellung abgebrochen.')
                if not is_dir and not info.is_dir():
                    with z.open(info) as src, stage.open('wb') as dst:
                        shutil.copyfileobj(src, dst)
                    mode = (info.external_attr >> 16) & 0o777
                    if mode:
                        os.chmod(stage, mode)
                continue
            if relative in seen:
                raise ValueError('Doppelter Archivpfad.')
            seen.add(relative)
            target = stage.joinpath(*PurePosixPath(relative).parts)
            if is_symlink:
                if not is_dir:
                    raise ValueError('Unsicherer Archivinhalt; Wiederherstellung abgebrochen.')
                deferred_symlinks.append((info, target))
                continue
            if info.is_dir():
                target.mkdir(parents=True, exist_ok=True)
                continue
            target.parent.mkdir(parents=True, exist_ok=True)
            with z.open(info) as src, target.open('wb') as dst:
                shutil.copyfileobj(src, dst)
            mode = (info.external_attr >> 16) & 0o777
            if mode:
                os.chmod(target, mode)
        # Pass 2: validate and recreate internal symlinks inside the staged directory.
        for info, link_path in deferred_symlinks:
            if info.file_size > 1024:
                raise ValueError('Unsicherer Archivinhalt; Wiederherstellung abgebrochen.')
            raw_target = z.read(info)
            try:
                link_text = raw_target.decode('utf-8')
            except UnicodeDecodeError as exc:
                raise ValueError('Unsicherer Archivinhalt; Wiederherstellung abgebrochen.') from exc
            safe_target = _resolve_safe_symlink_target(link_text, link_path, stage_resolved, selection)
            link_path.parent.mkdir(parents=True, exist_ok=True)
            os.symlink(safe_target, link_path)
        if not stage.exists():
            raise ValueError('Bestandteil konnte nicht gelesen werden.')
        if selection in MERGED_ITEMS and is_dir and dest.is_dir():
            _keep_newer(entries, archive_root, stage, dest)
        previous = replace_item(stage, dest)
        result = {'destination': str(dest), 'previous': str(previous) if previous else None}
        if selection == CLAUDE_SCHEDULED_TASKS:
            result['hint'] = TASKS_HINT
        return result


def _all_selections(z, provider, root, include_monitor):
    names = z.namelist()
    if provider == 'codex':
        selections = ['.codex/skills', '.codex/plugins'] + list(CODEX_FILES)
        for selection in selections:
            if not _has_entry(names, root, selection):
                raise ValueError('Das Backup ist unvollständig: ' + selection)
        if _has_entry(names, root, '.agents/skills'):
            selections.append('.agents/skills')
        if include_monitor and root + MONITOR_APP + '/Contents/Info.plist' in names:
            selections.append(MONITOR_APP)
    elif provider == 'antigravity':
        possible = list(ANTIGRAVITY_FILES) + ['.gemini/config/skills', '.gemini/config/plugins']
        selections = [s for s in possible if _has_entry(names, root, s)]
        if not selections:
            raise ValueError('Das Antigravity-Backup enthält keine wiederherstellbaren Bestandteile.')
    elif provider == 'claude':
        possible = list(CLAUDE_FILES) + ['.claude/skills', '.claude/plugins', CLAUDE_DESKTOP_SKILLS_PLUGIN]
        selections = [s for s in possible if _has_entry(names, root, s)]
        if CLAUDE_MCP_BACKUP not in selections and _has_entry(names, root, '.claude.json'):
            selections.append('.claude.json')
        if root + PONYTAIL_CONFIG in names and ponytail_installed(z, root):
            selections.append(PONYTAIL_CONFIG)
        for proj_name in _claude_memory_entries(names, root):
            selections.append(f'{CLAUDE_PROJECTS_ROOT}/{proj_name}/memory')
        for script_name in _claude_extra_script_entries(names, root):
            selections.append(f'.claude/{script_name}')
        if not selections:
            raise ValueError('Das Claude-Backup enthält keine wiederherstellbaren Bestandteile.')
    else:
        raise ValueError('Unbekannter Sicherungstyp.')
    return selections


def restore_all(z, provider='codex', root='codex sicherung/', include_monitor=True):
    links = read_xcode_links(z, provider=provider, root=root)
    selections = _all_selections(z, provider, root, include_monitor)
    completed = []
    try:
        for selection in selections:
            completed.append(restore(z, selection, provider=provider, root=root, allow_group=True))
        if links:
            restore_xcode_links(links, completed)
    except Exception as exc:
        errors = []
        for result in reversed(completed):
            dest = Path(result['destination'])
            previous = result['previous']
            try:
                if os.path.lexists(dest):
                    if dest.is_dir() and not dest.is_symlink():
                        shutil.rmtree(dest)
                    else:
                        dest.unlink()
                if previous:
                    os.rename(previous, dest)
            except OSError as rollback_error:
                errors.append(str(rollback_error))
        if errors:
            raise RuntimeError('Wiederherstellung fehlgeschlagen; Rücksetzen unvollständig: ' + '; '.join(errors)) from exc
        raise RuntimeError('Wiederherstellung fehlgeschlagen; bisherige Bestandteile wurden zurückgesetzt: ' + str(exc)) from exc
    result = {'count': len(completed), 'previous': [r['previous'] for r in completed if r['previous']]}
    if CLAUDE_SCHEDULED_TASKS in selections:
        result['hint'] = TASKS_HINT
    if MONITOR_APP in selections:
        result['monitorMessage'] = register_monitor(completed[len(selections) - 1]['destination'])
    return result


def main():
    if sys.argv[1:] == ['install-monitor']:
        result = install_monitor()
        result['monitorMessage'] = register_monitor(result['destination'])
        print(json.dumps(result, ensure_ascii=False))
        return
    if sys.argv[1:] == ['copies']:
        print(json.dumps(safety_copies(Path.home()), ensure_ascii=False))
        return
    if len(sys.argv) < 3:
        raise ValueError('Aufruf unvollständig.')
    with zipfile.ZipFile(sys.argv[2]) as z:
        names = z.namelist()
        provider, root = _detect_archive(names)
        if sys.argv[1] == 'list' and len(sys.argv) == 3:
            result = _without_empty_memory(available(z, provider=provider, root=root), names, root)
            if not result:
                raise ValueError('Keine wiederherstellbaren Bestandteile im Backup gefunden.')
        elif sys.argv[1] == 'restore' and len(sys.argv) == 4:
            result = restore(z, sys.argv[3], provider=provider, root=root)
            if sys.argv[3] == MONITOR_APP:
                result['monitorMessage'] = register_monitor(result['destination'])
        elif sys.argv[1] == 'restore-all' and sys.argv[3:] in ([], ['--without-monitor']):
            result = restore_all(z, provider=provider, root=root, include_monitor=len(sys.argv) == 3)
        elif sys.argv[1] == 'preview' and len(sys.argv) == 4:
            if sys.argv[3] == '--all':
                selections = _all_selections(z, provider, root, include_monitor=False)
            elif sys.argv[3] in {i['id'] for i in available(z, provider=provider, root=root)}:
                selections = [sys.argv[3]]
            else:
                raise ValueError('Dieser Bestandteil ist im Backup nicht verfügbar.')
            result = preview(z, root, selections, Path.home().resolve())
        else:
            raise ValueError('Unbekannte Aktion.')
    print(json.dumps(result, ensure_ascii=False))


if __name__ == '__main__':
    try:
        main()
    except Exception as exc:
        print(str(exc), file=sys.stderr)
        sys.exit(1)
