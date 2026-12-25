"""Read-only helpers: what a restore would change, and which safety copies exist."""
import os
import re
import stat
import time
from pathlib import Path, PurePosixPath

from backup_spec import CLAUDE_MCP_BACKUP, MERGED_ITEMS, MONITOR_APP

IGNORED = {'.DS_Store', '__pycache__'}
# Exactly the names replace_item() creates.
COPY_RE = re.compile(r'^\..+\.vor-wiederherstellung-\d{4}-\d{2}-\d{2}-\d{6}-\d{6}$')
COPY_TREES = ('.codex', '.agents', '.gemini', '.claude', '.config/ponytail',
              'Library/Application Support/Claude')
COPY_FOLDERS = ('', 'Applications', 'Library/LaunchAgents', 'Library/Application Support')


def preview(archive, root, selections, home):
    counts = {'new': 0, 'changed': 0, 'newer': 0, 'kept': 0, 'localOnly': 0, 'same': 0}
    for selection in selections:
        # Merged into ~/.claude.json or installed from the app bundle: nothing to compare.
        if selection in (CLAUDE_MCP_BACKUP, '.claude.json', MONITOR_APP):
            continue
        merged = selection in MERGED_ITEMS
        archive_root = root + selection
        dest = home.joinpath(*PurePosixPath(selection).parts)
        in_backup = set()
        for info in archive.infolist():
            name = info.filename
            if name != archive_root and not name.startswith(archive_root + '/'):
                continue
            path = PurePosixPath(name)
            if path.is_absolute() or '..' in path.parts:
                raise ValueError('Unsicherer Archivinhalt; Vorschau abgebrochen.')
            relative = name[len(archive_root):].strip('/')
            in_backup.add(relative)
            if info.is_dir() or stat.S_ISLNK(info.external_attr >> 16):
                continue
            target = dest.joinpath(*PurePosixPath(relative).parts) if relative else dest
            if target.is_symlink() or not target.is_file():
                counts['new'] += 1
            elif target.stat().st_size == info.file_size and target.read_bytes() == archive.read(info):
                counts['same'] += 1
            elif target.stat().st_mtime > time.mktime(info.date_time + (0, 0, -1)) + 2:
                # Newer files of merged folders stay; everywhere else they are replaced.
                counts['kept' if merged else 'newer'] += 1
            else:
                counts['changed'] += 1
        if dest.is_dir() and not merged:
            for current, folders, files in os.walk(dest):
                folders[:] = [f for f in folders if f not in IGNORED]
                for name in files:
                    relative = (Path(current) / name).relative_to(dest).as_posix()
                    if name not in IGNORED and relative not in in_backup:
                        counts['localOnly'] += 1
    return counts


def safety_copies(home):
    found = []
    for folder in COPY_FOLDERS:
        base = home / folder
        if base.is_dir():
            found += [p for p in base.iterdir() if COPY_RE.match(p.name)]
    for tree in COPY_TREES:
        for current, folders, files in os.walk(home / tree):
            found += [Path(current) / n for n in folders + files if COPY_RE.match(n)]
            folders[:] = [f for f in folders if not COPY_RE.match(f)]
    return sorted({str(p) for p in found})
