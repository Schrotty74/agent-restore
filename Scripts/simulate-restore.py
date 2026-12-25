#!/usr/bin/env python3
"""Simulated restore of the newest real backups into a temporary HOME.

Usage: python3 Scripts/simulate-restore.py <backup folder>
"""
import hashlib
import stat
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

sys.dont_write_bytecode = True

from backup_spec import ALL_PROVIDERS, CLAUDE_MCP_BACKUP, PONYTAIL_CONFIG, XCODE_LINKS_FILE, ponytail_installed

RESTORE = Path(__file__).resolve().parent / 'codex-einzeln-wiederherstellen.py'
# Not copied 1:1 by design: the readme, the Xcode link list, and the merged MCP config.
NOT_COPIED = {'WIEDERHERSTELLUNG.txt', XCODE_LINKS_FILE, CLAUDE_MCP_BACKUP}


def mismatches(archive, root, home):
    bad = []
    skipped = NOT_COPIED if ponytail_installed(archive, root) else NOT_COPIED | {PONYTAIL_CONFIG}
    for info in archive.infolist():
        rel = info.filename.removeprefix(root)
        if not rel or rel.startswith('__MACOSX/') or rel.rstrip('/') in skipped:
            continue
        path = home / rel
        if stat.S_ISLNK(info.external_attr >> 16):
            ok = path.is_symlink()
        elif info.is_dir():
            ok = path.is_dir()
        else:
            ok = path.is_file() and (
                hashlib.sha256(path.read_bytes()).digest() == hashlib.sha256(archive.read(info)).digest())
        if not ok:
            bad.append(rel)
    return bad


def check(backup, provider, work):
    home = work / provider
    (work / 'tmp').mkdir(exist_ok=True)
    home.mkdir()
    # macOS sandbox: the restore process may write inside the temporary folder only.
    profile = ('(version 1)(allow default)(deny network*)(deny file-write*)'
               f'(allow file-write* (subpath "{work}") (literal "/dev/null"))')
    command = ['/usr/bin/sandbox-exec', '-p', profile, sys.executable, '-B', str(RESTORE),
               'restore-all', str(backup), '--without-monitor']
    # Second run covers overwriting existing items.
    for _ in range(2):
        run = subprocess.run(command, env={'HOME': str(home), 'TMPDIR': str(work / 'tmp')},
                             capture_output=True, text=True)
        if run.returncode:
            return run.stderr.strip()
    with zipfile.ZipFile(backup) as archive:
        bad = mismatches(archive, f'{provider} sicherung/', home)
    return f'{len(bad)} Einträge fehlen oder weichen ab, z. B. {bad[0]}' if bad else ''


def main(argv):
    # The app's button checks what is there; the release check requires every provider.
    skip_missing = argv[1:] == ['--skip-missing']
    if len(argv) != 1 + skip_missing or not Path(argv[0]).is_dir():
        sys.exit('Aufruf: simulate-restore.py <Sicherungsordner> [--skip-missing]')
    failed = checked = False
    with tempfile.TemporaryDirectory(prefix='restore-sim-') as tmp:
        for provider in ALL_PROVIDERS:
            backups = sorted(Path(argv[0]).glob(f'{provider} sicherung *.zip'))
            if skip_missing and not backups:
                continue
            checked = True
            try:
                error = check(backups[-1], provider, Path(tmp).resolve()) if backups else 'keine Sicherung gefunden'
            except (OSError, zipfile.BadZipFile) as exc:
                error = str(exc)
            failed = failed or bool(error)
            name = backups[-1].name if backups else provider
            print(f'❌ {name}: {error}' if error else f'✅ {name}', flush=True)
    if not checked:
        print('Keine KI-Sicherung im Ordner gefunden.')
    return 1 if failed or not checked else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
