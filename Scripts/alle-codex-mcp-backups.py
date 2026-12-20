#!/usr/bin/env python3
"""Aktualisiert Codex-, Antigravity-, Claude- und MCP-Sicherungen an den gewählten Orten."""
import datetime
import filecmp
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
import zipfile
from pathlib import Path
from zoneinfo import ZoneInfo

USER_HOME = Path.home()
RESTORE = 'MCP-Wiederherstellung'
SERVER_CONFIG = USER_HOME / '.config/mcp-server/root'
MCP_START = USER_HOME / '.local/bin/mcp-server-start'
MAIL_CONFIG = USER_HOME / '.config/macos-mcp/mail.json'
GMAIL_CONFIG = USER_HOME / '.config/macos-mcp/gmail.json'
CODEX_ITEMS = ['.codex/skills', '.codex/plugins', '.codex/config.toml', '.codex/AGENTS.md', '.codex/hooks.json', '.agents/.skill-lock.json']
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
CLAUDE_ITEMS = [
    'Library/Application Support/Claude/claude_desktop_config.json',
    'Library/Application Support/Claude/config.json',
    'Library/Application Support/Claude/plugin-list',
    'Library/Application Support/Claude/local-agent-mode-sessions/skills-plugin',
    '.claude/CLAUDE.md',
    '.claude/settings.json',
    '.claude/settings.local.json',
    '.claude/skills',
    '.claude/agents',
    '.claude/commands',
    '.claude/plugins',
    '.claude/hooks',
    '.claude.json',
]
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
XCODE_SKILLS = 'Library/Developer/Xcode/CodingAssistant/codex/skills'
XCODE_SKILL_DIRS = (
    'Library/Developer/Xcode/CodingAssistant/codex/skills',
    'Library/Developer/Xcode/CodingAssistant/claude/skills',
    'Library/Developer/Xcode/CodingAssistant/gemini/.gemini/skills',
)
XCODE_LINKS_FILE = 'xcode-skill-links.json'
APPS = ['PhotoCraft', 'WordCraft', 'PixelmatorPro']
ZIP_RE = re.compile(r'^codex sicherung(?: (\d{4}-\d{2}-\d{2} \d{2}-\d{2}(?:-\d{2})?))?\.zip$')
STAMP_RE_TEMPLATE = r'^{prefix}(?: (\d{{4}}-\d{{2}}-\d{{2}} \d{{2}}-\d{{2}}(?:-\d{{2}})?))?\.zip$'


def fail(message):
    raise RuntimeError(message)


def run(args, **kwargs):
    p = subprocess.run(args, stdout=subprocess.PIPE, stderr=subprocess.PIPE, **kwargs)
    if p.returncode:
        fail('Ein Sicherungsschritt ist fehlgeschlagen: ' + Path(args[0]).name)
    return p.stdout


def digest(path):
    h = hashlib.sha256()
    with path.open('rb') as f:
        for block in iter(lambda: f.read(1024 * 1024), b''):
            h.update(block)
    return h.hexdigest()


def secure_password():
    dialog = 'text returned of (display dialog "Passwort des verschlüsselten Mail-Backups:" default answer "" with hidden answer buttons {"Abbrechen", "Fortfahren"} default button "Fortfahren")'
    p = subprocess.run(['/usr/bin/osascript', '-e', dialog], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    if p.returncode:
        fail('Passworteingabe abgebrochen; vorhandene Sicherungen bleiben erhalten.')
    return p.stdout.removesuffix(b'\n') + b'\0'


def credentials(mail_data):
    refs = set()
    for account in mail_data['accounts']:
        for transport in ('imap', 'smtp'):
            auth = account[transport]['auth']
            service, account_name = auth.get('keychainService'), auth.get('keychainAccount')
            if not isinstance(service, str) or not isinstance(account_name, str) or not service or not account_name:
                fail('Eine Mailkonfiguration hat keine eindeutige Schlüsselbund-Referenz.')
            refs.add((service, account_name))
    if not refs:
        fail('Keine Mailzugänge für die Sicherung gefunden.')
    result = []
    for service, account_name in sorted(refs):
        proc = subprocess.run(['/usr/bin/security', 'find-generic-password', '-s', service, '-a', account_name, '-w'], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
        if proc.returncode:
            fail('Ein MCP-Mailzugang ist im Schlüsselbund nicht lesbar. Keine Zugangsdaten wurden ausgegeben.')
        result.append({'service': service, 'account': account_name, 'password': proc.stdout.removesuffix(b'\n').decode('utf-8')})
    return result


def manifest(root):
    lines = []
    for path in sorted(root.rglob('*')):
        rel = path.relative_to(root).as_posix()
        if rel in ('MANIFEST.sha256', '.DS_Store') or rel.startswith('.fseventsd/') or path.is_symlink() or not path.is_file():
            continue
        if '\n' in rel:
            fail('Ein Dateiname kann nicht sicher in der Backup-Prüfliste gespeichert werden.')
        lines.append(digest(path) + '  ' + rel + '\n')
    (root / 'MANIFEST.sha256').write_text(''.join(lines), encoding='utf-8')
    for line in lines:
        expected, rel = line.rstrip('\n').split('  ', 1)
        if digest(root / rel) != expected:
            fail('Die Inhaltsprüfung der Mail-Sicherung ist fehlgeschlagen.')
    return len(lines)


def build_mail(old_image, dest, server_root, password, mail_data, entries):
    shutil.copy2(old_image, dest)
    if not filecmp.cmp(old_image, dest, shallow=False):
        fail('Die Vorlage der verschlüsselten Mail-Sicherung konnte nicht kopiert werden.')
    output = run(['/usr/bin/hdiutil', 'attach', '-stdinpass', '-plist', '-nobrowse', str(dest)], input=password)
    import plistlib
    ent = next((x for x in plistlib.loads(output)['system-entities'] if x.get('mount-point')), None)
    if not ent:
        fail('Das verschlüsselte Mail-Backup konnte nicht eingebunden werden.')
    root = Path(ent['mount-point'])
    try:
        portable = root / 'source'
        snapshot = root / 'installed-snapshot'
        private = root / 'local-private'
        if not all(p.is_dir() for p in (portable, snapshot, private)) or not (portable / 'scripts/build.mjs').is_file():
            fail('Die Mail-Backupvorlage ist unvollständig.')
        current = server_root / 'macos-mcp'
        a = json.loads((current / 'package.json').read_text())
        b = json.loads((portable / 'package.json').read_text())
        if any(a.get(key, {}) != b.get(key, {}) for key in ('dependencies', 'devDependencies')):
            fail('Mail-MCP-Abhängigkeiten unterscheiden sich von der Wiederherstellungsvorlage; manuelle Prüfung erforderlich.')
        run(['/usr/bin/rsync', '-a', '--delete', str(current) + '/', str(snapshot) + '/'])
        run(['/usr/bin/rsync', '-a', '--delete', '--exclude=.DS_Store', str(current / 'src') + '/', str(portable / 'src') + '/'])
        (private / 'mail.json').write_text(json.dumps(mail_data, ensure_ascii=False, indent=2), encoding='utf-8')
        os.chmod(private / 'mail.json', 0o600)
        if GMAIL_CONFIG.is_file():
            shutil.copy2(GMAIL_CONFIG, private / 'gmail.json')
            os.chmod(private / 'gmail.json', 0o600)
        path = private / 'mcp-keychain-credentials.json'
        path.write_text(json.dumps(entries, ensure_ascii=False), encoding='utf-8')
        os.chmod(path, 0o600)
        count = manifest(root)
        print(f'Mail-Backup: {count} Dateien geprüft.', flush=True)
    finally:
        p = subprocess.run(['/usr/bin/hdiutil', 'detach', ent['dev-entry'], '-quiet'], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        if p.returncode:
            fail('Das Mail-Backup ist noch eingebunden; der temporäre Ordner muss erhalten bleiben.')


def provider_skill_candidates(provider, name):
    if provider == 'codex':
        return [USER_HOME / '.codex/skills' / name]
    if provider == 'antigravity':
        candidates = [USER_HOME / '.gemini/config/skills' / name]
        plugins_dir = USER_HOME / '.gemini/config/plugins'
        if plugins_dir.is_dir():
            for plugin in sorted(plugins_dir.iterdir()):
                if plugin.is_dir() and not plugin.name.startswith('.'):
                    candidates.append(plugin / 'skills' / name)
        return candidates
    if provider == 'claude':
        return [USER_HOME / '.claude/skills' / name]
    return []


def xcode_humanizer_links(provider='codex'):
    found = []
    for xcode_dir in XCODE_SKILL_DIRS:
        for name in ('humanizer', 'humanizer-de'):
            link = USER_HOME / xcode_dir / name
            if not (link.is_symlink() and link.is_dir()):
                continue
            for skill in provider_skill_candidates(provider, name):
                if (skill / 'SKILL.md').is_file() and link.samefile(skill):
                    found.append({
                        'name': name,
                        'xcodeDir': xcode_dir,
                        'target': skill.relative_to(USER_HOME).as_posix(),
                    })
                    break
    if (
        provider == 'codex'
        and all(
            entry['xcodeDir'] == XCODE_SKILLS and entry['target'] == f".codex/skills/{entry['name']}"
            for entry in found
        )
    ):
        return [entry['name'] for entry in found]
    return found


def build_codex(stage, name, old_zip):
    # Isoliertes Arbeitsverzeichnis mit 0700; enthält dieselben Daten wie das bewusst unverschlüsselte Codex-Backup.
    with tempfile.TemporaryDirectory(prefix='codex-sicherung-') as temp:
        folder = Path(temp) / 'codex sicherung'
        folder.mkdir(mode=0o700)
        for item in CODEX_ITEMS:
            source = USER_HOME / item
            target = folder / item
            target.parent.mkdir(parents=True, exist_ok=True)
            if source.is_dir():
                shutil.copytree(source, target, symlinks=True)
            else:
                shutil.copy2(source, target, follow_symlinks=False)
        links = xcode_humanizer_links()
        if links:
            (folder / XCODE_LINKS_FILE).write_text(json.dumps(links), encoding='utf-8')
        monitor = USER_HOME / MONITOR_APP
        has_monitor = (monitor / 'Contents/Info.plist').is_file()
        if has_monitor:
            run(['/usr/bin/ditto', str(monitor), str(folder / MONITOR_APP)])
        with zipfile.ZipFile(old_zip) as archive:
            docs = [n for n in archive.namelist() if n.startswith('codex sicherung/') and '/' not in n[len('codex sicherung/'):] and 'wiederherstell' in n.lower() and not n.endswith('/')]
            for doc in docs:
                (folder / Path(doc).name).write_bytes(archive.read(doc))
        output = stage / name
        run(['/usr/bin/ditto', '-c', '-k', '--sequesterRsrc', '--keepParent', str(folder), str(output)])
    with zipfile.ZipFile(output) as archive:
        bad = archive.testzip()
        if bad:
            fail('Die Codex-ZIP ist beschädigt.')
        names = archive.namelist()
        if has_monitor and 'codex sicherung/' + MONITOR_APP + '/Contents/Info.plist' not in names:
            fail('Die Codex-Monitor-App fehlt im ZIP.')
        for item in CODEX_ITEMS:
            prefix = 'codex sicherung/' + item
            if not any(n == prefix or n.startswith(prefix + '/') for n in names):
                fail('Ein erforderlicher Codex-Bestandteil fehlt im ZIP.')
    return output


def provider_has_local_data(provider):
    if provider == 'codex':
        return all((USER_HOME / rel).exists() for rel in CODEX_ITEMS)
    spec = PROVIDER_SPECS[provider]
    return any((USER_HOME / rel).exists() for rel in spec['items'])


def build_provider_zip(stage, filename, root_name, items, provider=None):
    ignore = shutil.ignore_patterns('.DS_Store', 'node_modules', '__pycache__')
    copied = []
    with tempfile.TemporaryDirectory(prefix='ki-sicherung-') as temp:
        folder = Path(temp) / root_name
        folder.mkdir(mode=0o700)
        for item in items:
            source = USER_HOME / item
            if not source.exists() and not source.is_symlink():
                continue
            target = folder / item
            target.parent.mkdir(parents=True, exist_ok=True)
            if source.is_dir() and not source.is_symlink():
                shutil.copytree(source, target, symlinks=True, ignore=ignore)
            else:
                shutil.copy2(source, target, follow_symlinks=False)
            copied.append(item)
        if not copied:
            fail(f'Keine vorhandenen Konfigurationsdateien für „{root_name}“ gefunden.')
        if provider:
            links = xcode_humanizer_links(provider)
            if links:
                (folder / XCODE_LINKS_FILE).write_text(json.dumps(links), encoding='utf-8')
        output = stage / filename
        run(['/usr/bin/ditto', '-c', '-k', '--sequesterRsrc', '--keepParent', str(folder), str(output)])
    with zipfile.ZipFile(output) as archive:
        bad = archive.testzip()
        if bad:
            fail(f'Die Sicherung {filename} ist beschädigt.')
        names = archive.namelist()
        for item in copied:
            prefix = root_name + '/' + item
            if not any(n == prefix or n.startswith(prefix + '/') for n in names):
                fail(f'Ein Bestandteil fehlt im Archiv {filename}: {item}')
    return output


def old_provider_backups(directory, prefix, markers):
    pattern = re.compile(STAMP_RE_TEMPLATE.format(prefix=re.escape(prefix)))
    found = []
    for p in directory.iterdir():
        match = pattern.fullmatch(p.name)
        if not match or not p.is_file() or p.is_symlink():
            continue
        try:
            with zipfile.ZipFile(p) as z:
                names = z.namelist()
                root_prefix = prefix + '/'
                if not any(
                    any(n == root_prefix + m or n.startswith(root_prefix + m) for m in markers)
                    for n in names
                ):
                    continue
            stamp = p.stat().st_mtime if not match[1] else datetime.datetime.strptime(
                match[1], '%Y-%m-%d %H-%M' if len(match[1]) == 16 else '%Y-%m-%d %H-%M-%S'
            ).replace(tzinfo=ZoneInfo('Europe/Vienna')).timestamp()
            found.append((stamp, p))
        except (OSError, ValueError, zipfile.BadZipFile):
            continue
    return [p for _, p in sorted(found)]


def build_app(stage, server_root, name):
    dest = stage / (name + '.tar.gz')
    args = ['/usr/bin/tar', '-czf', str(dest), '-C', str(server_root), name]
    if name in ('PhotoCraft', 'WordCraft'):
        args += ['-C', '/Applications', name + '.app']
    run(args)
    with tarfile.open(dest, 'r:gz') as archive:
        names = {x.name for x in archive}
        if name == 'WordCraft' and 'WordCraft/wordcraft-mcp' not in names:
            fail('Der WordCraft-Starthelfer fehlt im Backup.')
        if name == 'PhotoCraft' and 'PhotoCraft/photocraft-sichtbar-mcp' not in names:
            fail('Der PhotoCraft-Starthelfer fehlt im Backup.')
        if name == 'PixelmatorPro' and 'PixelmatorPro/node_modules/pixelmator-pro-mcp/dist/index.js' not in names:
            fail('Der Pixelmator-MCP fehlt im Backup.')
    (stage / (name + '.sha256')).write_text(digest(dest) + '  ' + name + '.tar.gz\n')
    return dest


def old_codex_backups(directory):
    found = []
    for p in directory.iterdir():
        match = ZIP_RE.fullmatch(p.name)
        if not match or not p.is_file() or p.is_symlink():
            continue
        try:
            with zipfile.ZipFile(p) as z:
                names = z.namelist()
                if not any(n == 'codex sicherung/.codex/AGENTS.md' or re.fullmatch(r'codex sicherung/Users/[^/]+/\.codex/AGENTS\.md', n) for n in names):
                    continue
            stamp = p.stat().st_mtime if not match[1] else datetime.datetime.strptime(match[1], '%Y-%m-%d %H-%M' if len(match[1]) == 16 else '%Y-%m-%d %H-%M-%S').replace(tzinfo=ZoneInfo('Europe/Vienna')).timestamp()
            found.append((stamp, p))
        except (OSError, ValueError, zipfile.BadZipFile):
            continue
    return [p for _, p in sorted(found)]


def valid_previous(folder, name):
    if not folder.exists():
        return
    allowed = {'ANLEITUNG.md', 'Wiederherstellen.command', 'MCP Wiederherstellen.command', 'wiederherstellen.mjs', 'keychain.swift', 'mcp-server-start', name + '.sha256', name + '.tar.gz', '.DS_Store'}
    for item in folder.iterdir():
        if not item.is_file() or not (item.name in allowed or (name == 'AppleMail' and item.name.startswith('MCP Plugin Backup Finder ') and item.suffix == '.sparseimage')):
            fail('Ältere Sicherung enthält unbekannte Dateien; nichts wird gelöscht.')


def main(check_only=False):
    local = Path(os.environ.get('CODEX_RESTORE_LOCAL', ''))
    secondary_path = os.environ.get('CODEX_RESTORE_CLOUD', '')
    if not local.is_absolute():
        fail('Bitte einen lokalen Sicherungsordner auswählen.')
    local = local.resolve()
    destinations = [local]
    if secondary_path:
        secondary = Path(secondary_path)
        if not secondary.is_absolute():
            fail('Der Pfad des zweiten Sicherungsordners muss absolut sein.')
        secondary = secondary.resolve()
        if local == secondary or local in secondary.parents or secondary in local.parents:
            fail('Die Sicherungsordner müssen verschieden sein und dürfen nicht ineinander liegen.')
        destinations.append(secondary)

    if 'CODEX_RESTORE_PROVIDERS' in os.environ:
        raw_providers = os.environ.get('CODEX_RESTORE_PROVIDERS', '').strip()
        providers = []
        for entry in raw_providers.split(','):
            name = entry.strip().lower()
            if not name:
                continue
            if name not in ALL_PROVIDERS:
                fail(f'Unbekannter KI-Anbieter: {name}')
            if name not in providers:
                providers.append(name)
    else:
        providers = ['codex'] + [p for p in ('antigravity', 'claude') if provider_has_local_data(p)]

    include_mcps_raw = os.environ.get('CODEX_RESTORE_INCLUDE_MCPS', '1').strip().lower()
    if include_mcps_raw not in ('0', '1', 'true', 'false'):
        fail('Ungültiger Wert für CODEX_RESTORE_INCLUDE_MCPS.')
    include_mcps = include_mcps_raw in ('1', 'true')

    if not providers and not include_mcps:
        fail('Bitte mindestens eine KI oder MCPs für die Sicherung auswählen.')

    for base in destinations:
        if not base.is_dir():
            fail(f'Sicherungsordner nicht erreichbar: {base}')
        if include_mcps:
            if not (base / RESTORE).is_dir():
                fail(f'Im Sicherungsordner fehlt der Unterordner {RESTORE}: {base}')
            for name in ['AppleMail'] + APPS:
                folder = base / RESTORE / ('MCP.' + name)
                if not folder.is_dir():
                    fail('Ein MCP-Sicherungsordner fehlt: ' + name)
                valid_previous(folder / 'Vorherige Sicherung', name)
                docs = ['ANLEITUNG.md', 'mcp-server-start'] + (['MCP Wiederherstellen.command', 'wiederherstellen.mjs', 'keychain.swift'] if name == 'AppleMail' else ['Wiederherstellen.command'])
                if not all((folder / doc).is_file() for doc in docs):
                    fail('Eine Wiederherstellungsdatei fehlt: ' + name)
                if name == 'AppleMail':
                    if len(list(folder.glob('MCP Plugin Backup Finder *.sparseimage'))) != 1:
                        fail('Das aktuelle Mail-Backup ist nicht eindeutig.')
                elif not all((folder / (name + suffix)).is_file() for suffix in ('.tar.gz', '.sha256')):
                    fail('Ein aktuelles MCP-Backup oder seine Prüfsumme fehlt: ' + name)

    if 'codex' in providers:
        for rel in CODEX_ITEMS:
            if not (USER_HOME / rel).exists():
                fail('Eine erforderliche Codex-Datei fehlt: ' + rel)
    for provider in providers:
        if provider in PROVIDER_SPECS and not provider_has_local_data(provider):
            fail(f'Keine lokalen Dateien für {PROVIDER_SPECS[provider]["label"]} gefunden.')

    server_root = None
    mail_data = None
    mail_images = []
    if include_mcps:
        if not SERVER_CONFIG.is_file() or not MCP_START.is_file() or not MAIL_CONFIG.is_file():
            fail('MCP-Ort, Starthelfer oder Mailkonfiguration fehlt.')
        server_root = Path(SERVER_CONFIG.read_text().strip())
        for name in ['macos-mcp'] + APPS:
            if not (server_root / name).is_dir():
                fail('Ein MCP-Serverordner fehlt: ' + name)
        additional = sorted(p.name for p in server_root.iterdir() if p.is_dir() and not p.name.startswith('.') and p.name not in ['macos-mcp'] + APPS)
        if additional:
            fail('Weitere MCP-Ordner müssen zuerst in den Sicherungsablauf aufgenommen werden: ' + ', '.join(additional))
        for name in ('PhotoCraft', 'WordCraft'):
            if not Path('/Applications', name + '.app').is_dir():
                fail('Die zu sichernde App fehlt: ' + name)
        mail_data = json.loads(MAIL_CONFIG.read_text())
        mail_images = sorted((local / RESTORE / 'MCP.AppleMail').glob('MCP Plugin Backup Finder *.sparseimage'))
        if len(mail_images) != 1:
            fail('Die bisherige Mail-Sicherung ist nicht eindeutig vorhanden.')

    zips = old_codex_backups(local) if 'codex' in providers else []
    if 'codex' in providers and not zips:
        fail('Die bisherige Codex-Sicherung ist nicht eindeutig vorhanden.')

    if check_only:
        print('Voraussetzungen geprüft. Es wurden keine Daten verändert.')
        return

    password = None
    entries = None
    if include_mcps:
        print('Bitte gib das Passwort für das verschlüsselte Mail-Backup ein.', flush=True)
        password = secure_password()
        print('Mail-Zugangsdaten werden aus dem Schlüsselbund gelesen …', flush=True)
        entries = credentials(mail_data)

    stamp = datetime.datetime.now(ZoneInfo('Europe/Vienna')).strftime('%Y-%m-%d %H-%M-%S')
    provider_zipnames = {}
    if 'codex' in providers:
        provider_zipnames['codex'] = 'codex sicherung ' + stamp + '.zip'
    for provider in providers:
        if provider in PROVIDER_SPECS:
            provider_zipnames[provider] = f'{PROVIDER_SPECS[provider]["prefix"]} {stamp}.zip'
    imagename = 'MCP Plugin Backup Finder ' + stamp + '.sparseimage'
    stage_name = '.gemeinsame-sicherung-' + stamp
    stages = [base / stage_name for base in destinations]
    if any(p.exists() for p in stages):
        fail('Ein temporärer Sicherungsordner existiert bereits.')
    for name in provider_zipnames.values():
        if any((base / name).exists() for base in destinations):
            fail('Eine Sicherung mit diesem Namen existiert bereits; nichts wird überschrieben.')
    if include_mcps and any((base / RESTORE / 'MCP.AppleMail' / imagename).exists() for base in destinations):
        fail('Eine Sicherung mit diesem Namen existiert bereits; nichts wird überschrieben.')
    for p in stages:
        p.mkdir(mode=0o700)
    promotion_started = False
    completed = False
    try:
        if 'codex' in providers:
            print('Erstelle Codex-Konfigurationssicherung.', flush=True)
            build_codex(stages[0], provider_zipnames['codex'], zips[-1])
        for provider in providers:
            if provider in PROVIDER_SPECS:
                spec = PROVIDER_SPECS[provider]
                print(f'Erstelle {spec["label"]}-Konfigurationssicherung.', flush=True)
                build_provider_zip(stages[0], provider_zipnames[provider], spec['root'], spec['items'], provider=provider)
        if include_mcps:
            print('Erstelle verschlüsselte Mail-Sicherung.', flush=True)
            build_mail(mail_images[0], stages[0] / imagename, server_root, password, mail_data, entries)
            del password, entries, mail_data
            for name in APPS:
                print('Sichere ' + name + '.', flush=True)
                build_app(stages[0], server_root, name)
        if len(stages) == 2:
            for item in stages[0].iterdir():
                if not item.is_file():
                    fail('Unerwartete Datei im Sicherungsordner.')
                copy = stages[1] / item.name
                shutil.copy2(item, copy)
                if digest(item) != digest(copy):
                    fail('Die Sicherungskopien sind nicht identisch.')
            print('Alle neuen Sicherungen sind an beiden Orten geprüft und identisch.', flush=True)
        # Erst nach der Prüfung der neuen Sicherung alte Sicherungen rotieren.
        promotion_started = True
        if include_mcps:
            for name in ['AppleMail'] + APPS:
                for base, stage in zip(destinations, stages):
                    folder = base / RESTORE / ('MCP.' + name)
                    previous = folder / 'Vorherige Sicherung'
                    if previous.exists():
                        shutil.rmtree(previous)
                    previous.mkdir()
                    docs = ['ANLEITUNG.md', 'mcp-server-start'] + (['MCP Wiederherstellen.command', 'wiederherstellen.mjs', 'keychain.swift'] if name == 'AppleMail' else ['Wiederherstellen.command'])
                    for doc in docs:
                        if not (folder / doc).is_file():
                            fail('Wiederherstellungsdatei fehlt: ' + name)
                        shutil.copy2(folder / doc, previous / doc)
                    if name == 'AppleMail':
                        current = list(folder.glob('MCP Plugin Backup Finder *.sparseimage'))
                        if len(current) != 1:
                            fail('Aktuelles Mail-Backup ist nicht eindeutig.')
                        shutil.move(str(current[0]), str(previous / current[0].name))
                        shutil.move(str(stage / imagename), str(folder / imagename))
                    else:
                        for suffix in ('.tar.gz', '.sha256'):
                            f = name + suffix
                            shutil.move(str(folder / f), str(previous / f))
                            shutil.move(str(stage / f), str(folder / f))
        for provider, filename in provider_zipnames.items():
            for base, stage in zip(destinations, stages):
                shutil.move(str(stage / filename), str(base / filename))
            for base in destinations:
                if provider == 'codex':
                    for old in old_codex_backups(base)[:-2]:
                        old.unlink()
                else:
                    spec = PROVIDER_SPECS[provider]
                    for old in old_provider_backups(base, spec['prefix'], spec['markers'])[:-2]:
                        old.unlink()
        completed = True
        summary = [
            'Codex' if p == 'codex' else PROVIDER_SPECS[p]['label']
            for p in providers
        ]
        if include_mcps:
            summary.append('alle vier MCPs')
        print('Fertig: Gesichert wurden ' + ', '.join(summary) + '.', flush=True)
    finally:
        # Niemals ein eventuell noch eingebundenes verschlüsseltes Volume entfernen.
        info = subprocess.run(['/usr/bin/hdiutil', 'info'], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
        for stage in stages:
            if stage.exists() and info.returncode == 0 and str(stage) not in info.stdout and (completed or not promotion_started):
                shutil.rmtree(stage)
            elif stage.exists():
                print('Ein temporärer Sicherungsordner bleibt zur sicheren Prüfung erhalten:', stage, flush=True)


if __name__ == '__main__':
    try:
        if len(sys.argv) > 2 or (len(sys.argv) == 2 and sys.argv[1] != '--check'):
            fail('Unbekannte Option.')
        main(len(sys.argv) == 2)
    except (OSError, ValueError, KeyError, RuntimeError, zipfile.BadZipFile, tarfile.TarError) as exc:
        print(str(exc), file=sys.stderr, flush=True)
        sys.exit(1)
