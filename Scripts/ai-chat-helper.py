#!/usr/bin/env python3
"""List, back up, and restore local Google Antigravity and Claude chats."""
import datetime
import json
import os
import re
import shutil
import sqlite3
import sys
import tempfile
from pathlib import Path
from urllib.parse import unquote, urlparse

HOME = Path.home().resolve()
AGY_DIR = HOME / '.gemini/antigravity'
CLAUDE_DIR = HOME / '.claude'
CLAUDE_PROJECTS = CLAUDE_DIR / 'projects'
CLAUDE_APP_SUPPORT = HOME / 'Library/Application Support/Claude'
CLAUDE_APP_SESSIONS = CLAUDE_APP_SUPPORT / 'claude-code-sessions'

UUID_RE = re.compile(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$')
SAFE_ID_RE = re.compile(r'^[A-Za-z0-9._-]+$')
AGY_MANIFEST = 'antigravity-chat-backup.json'
CLAUDE_MANIFEST = 'claude-chat-backup.json'


def fail(message):
    raise ValueError(message)


def slugify(text, fallback='chat'):
    cleaned = re.sub(r'[^A-Za-z0-9äöüÄÖÜß]+', '-', text or '').strip('-').lower()
    cleaned = cleaned[:48].strip('-')
    return cleaned or fallback


def ensure_outside(dest, forbidden_dirs):
    resolved_dest = dest.resolve()
    for root in forbidden_dirs:
        resolved_root = root.resolve()
        if resolved_dest == resolved_root or resolved_root in resolved_dest.parents:
            fail(f'Bitte wähle einen Zielordner außerhalb von {root}.')


def decode_workspace_uri(raw):
    if not raw:
        return ''
    text = raw.strip()
    if text.startswith('['):
        try:
            items = json.loads(text)
            if isinstance(items, list) and items and isinstance(items[0], str):
                text = items[0]
        except ValueError:
            pass
    elif ',' in text and text.startswith('file://'):
        text = text.split(',', 1)[0].strip()
    if text.startswith('file://'):
        return unquote(urlparse(text).path)
    return text


def normalize_iso(raw):
    if not raw:
        return datetime.datetime.now(datetime.timezone.utc).isoformat()
    text = str(raw).strip()
    if text.endswith('Z'):
        return text
    if 'T' in text:
        return text
    return text.replace(' ', 'T')


def sqlite_integrity_ok(db_path):
    conn = sqlite3.connect(f'file:{db_path}?mode=ro', uri=True)
    try:
        row = conn.execute('PRAGMA integrity_check').fetchone()
        return row is not None and row[0] == 'ok'
    finally:
        conn.close()


def sqlite_backup(src_path, dst_path):
    src = sqlite3.connect(f'file:{src_path}?mode=ro', uri=True)
    dst = sqlite3.connect(str(dst_path))
    try:
        src.backup(dst)
        dst.commit()
    finally:
        dst.close()
        src.close()
    if not sqlite_integrity_ok(dst_path):
        fail('Die gesicherte SQLite-Datenbank hat die Integritätsprüfung nicht bestanden.')


def _open_summaries_db(db_path):
    try:
        conn = sqlite3.connect(f'file:{db_path}?mode=ro', uri=True)
        conn.execute('SELECT 1 FROM conversation_summaries LIMIT 1').fetchone()
        return conn, None
    except sqlite3.Error:
        tmp = tempfile.TemporaryDirectory(prefix='agy-summaries-')
        tmp_db = Path(tmp.name) / db_path.name
        shutil.copy2(db_path, tmp_db)
        for suffix in ('-wal', '-shm'):
            sidecar = db_path.with_name(db_path.name + suffix)
            if sidecar.is_file():
                shutil.copy2(sidecar, Path(tmp.name) / sidecar.name)
        conn = sqlite3.connect(str(tmp_db))
        return conn, tmp


def _agy_summary_map():
    summaries_db = AGY_DIR / 'conversation_summaries.db'
    if not summaries_db.is_file():
        return {}
    conn, tmp = _open_summaries_db(summaries_db)
    try:
        rows = conn.execute(
            'SELECT conversation_id, title, preview, workspace_uris, last_modified_time, '
            'parent_conversation_id, nesting_depth '
            'FROM conversation_summaries'
        ).fetchall()
        result = {}
        for cid, title, preview, ws, mtime, parent_id, depth in rows:
            result[cid] = {
                'title': (title or '').strip(),
                'preview': (preview or '').strip(),
                'workspace': decode_workspace_uri(ws),
                'date': normalize_iso(mtime),
                'is_subagent': bool((parent_id or '').strip()) or int(depth or 0) > 0,
            }
        return result
    finally:
        conn.close()
        if tmp is not None:
            tmp.cleanup()


def _agy_is_archived(cid):
    annotation = AGY_DIR / 'annotations' / f'{cid}.pbtxt'
    if not annotation.is_file() or annotation.is_symlink():
        return False
    try:
        raw = annotation.read_text(encoding='utf-8', errors='replace')
    except OSError:
        return False
    stripped = re.sub(r'"(?:\\.|[^"\\])*"', '""', raw)
    return bool(re.search(r'(?:^|\s)archived\s*:\s*true(?:\s|$)', stripped))


def list_antigravity():
    conv_dir = AGY_DIR / 'conversations'
    if not conv_dir.is_dir():
        return []
    summaries = _agy_summary_map()
    chats = []
    for db_file in sorted(conv_dir.glob('*.db')):
        if not db_file.is_file() or db_file.is_symlink():
            continue
        cid = db_file.stem
        if not SAFE_ID_RE.fullmatch(cid):
            continue
        info = summaries.get(cid, {})
        if info.get('is_subagent'):
            continue
        raw_title = info.get('title') or info.get('preview') or ''
        title = ' '.join(raw_title.split())[:90] if raw_title else f'Antigravity-Chat {cid[:8]}'
        mtime = datetime.datetime.fromtimestamp(db_file.stat().st_mtime, tz=datetime.timezone.utc).isoformat()
        chats.append({
            'id': cid,
            'provider': 'antigravity',
            'title': title,
            'project': info.get('workspace', ''),
            'date': info.get('date') or mtime,
            'isArchived': _agy_is_archived(cid),
            'sourcePath': str(db_file),
        })
    chats.sort(key=lambda c: c['date'], reverse=True)
    return chats


def _render_antigravity_markdown(transcript_path, title, cid):
    lines = [f'# {title}', '', f'- Anbieter: Google Antigravity', f'- ID: `{cid}`', '']
    if not transcript_path.is_file():
        return '\n'.join(lines) + '\n(Kein Transkript gefunden – Original-Datenbank ist vollständig gesichert.)\n'
    has_messages = False
    with transcript_path.open('r', encoding='utf-8', errors='replace') as fh:
        for raw_line in fh:
            raw_line = raw_line.strip()
            if not raw_line:
                continue
            try:
                record = json.loads(raw_line)
            except ValueError:
                continue
            if not isinstance(record, dict):
                continue
            role = str(record.get('role') or record.get('type') or '').strip().lower()
            if role in ('user', 'human', 'user_input'):
                heading = 'Nutzer'
            elif role in ('assistant', 'model', 'agent', 'response'):
                heading = 'Antigravity'
            else:
                continue
            content = record.get('content') or record.get('text') or record.get('message') or ''
            if isinstance(content, list):
                parts = []
                for part in content:
                    if isinstance(part, str):
                        parts.append(part)
                    elif isinstance(part, dict) and isinstance(part.get('text'), str):
                        parts.append(part['text'])
                text = '\n'.join(parts).strip()
            elif isinstance(content, str):
                text = content.strip()
            else:
                text = ''
            if not text:
                continue
            has_messages = True
            lines.extend([f'## {heading}', '', text, ''])
    if not has_messages:
        lines.append('(Keine lesbaren Textnachrichten im Transkript gefunden – Original-Datenbank ist vollständig gesichert.)')
    return '\n'.join(lines).rstrip() + '\n'


def backup_antigravity(cid, dest_dir, include_markdown, summaries=None):
    if not UUID_RE.fullmatch(cid) and not SAFE_ID_RE.fullmatch(cid):
        fail('Ungültige Antigravity-Chat-ID.')
    dest = Path(dest_dir).expanduser()
    ensure_outside(dest, [AGY_DIR])
    src_db = AGY_DIR / 'conversations' / f'{cid}.db'
    if not src_db.is_file():
        fail(f'Antigravity-Datenbank nicht gefunden: {cid}')
    if summaries is None:
        summaries = _agy_summary_map()
    info = summaries.get(cid, {})
    title = info.get('title') or info.get('preview') or f'Antigravity-Chat {cid[:8]}'
    title = ' '.join(title.split())[:90]
    project = info.get('workspace', '')
    date_str = info.get('date') or datetime.datetime.fromtimestamp(src_db.stat().st_mtime, tz=datetime.timezone.utc).isoformat()
    stamp = datetime.datetime.now().strftime('%Y-%m-%d')
    folder_name = f'{stamp}-{slugify(title, "antigravity-chat")}-{cid[:8]}'
    dest.mkdir(parents=True, exist_ok=True)
    target = dest / folder_name
    counter = 2
    while target.exists():
        target = dest / f'{folder_name}-{counter}'
        counter += 1
    target.mkdir(mode=0o700)
    try:
        sqlite_backup(src_db, target / 'conversation.db')
        annotation = AGY_DIR / 'annotations' / f'{cid}.pbtxt'
        if annotation.is_file() and not annotation.is_symlink():
            shutil.copy2(annotation, target / 'annotations.pbtxt')
        brain_src = AGY_DIR / 'brain' / cid
        if brain_src.is_dir() and not brain_src.is_symlink():
            shutil.copytree(
                brain_src,
                target / 'brain',
                symlinks=True,
                ignore=shutil.ignore_patterns('.DS_Store'),
            )
        manifest = {
            'format': 'antigravity-chat-v1',
            'provider': 'antigravity',
            'id': cid,
            'title': title,
            'project': project,
            'date': date_str,
            'isArchived': _agy_is_archived(cid),
        }
        (target / AGY_MANIFEST).write_text(json.dumps(manifest, ensure_ascii=False, indent=2), encoding='utf-8')
        if include_markdown:
            transcript = brain_src / '.system_generated/logs/transcript.jsonl'
            md_text = _render_antigravity_markdown(transcript, title, cid)
            (target / f'{slugify(title, "chat")}.md').write_text(md_text, encoding='utf-8')
    except BaseException:
        shutil.rmtree(target, ignore_errors=True)
        raise
    return {'id': cid, 'provider': 'antigravity', 'folder': str(target)}


def restore_antigravity(source_path):
    source = Path(source_path).expanduser()
    if source.is_file() and source.name == AGY_MANIFEST:
        source = source.parent
    if not source.is_dir() or source.is_symlink():
        fail('Bitte einen gültigen Antigravity-Chat-Sicherungsordner auswählen.')
    manifest_file = source / AGY_MANIFEST
    db_file = source / 'conversation.db'
    if not manifest_file.is_file() or not db_file.is_file():
        fail('Im Sicherungsordner fehlen antigravity-chat-backup.json oder conversation.db.')
    manifest = json.loads(manifest_file.read_text(encoding='utf-8'))
    cid = str(manifest.get('id') or '').strip()
    if not UUID_RE.fullmatch(cid):
        fail('Die Chat-ID im Sicherungs-Manifest ist ungültig.')
    if not sqlite_integrity_ok(db_file):
        fail('Die gesicherte Antigravity-Datenbank ist beschädigt.')

    conv_dir = AGY_DIR / 'conversations'
    target_db = conv_dir / f'{cid}.db'
    if os.path.lexists(target_db):
        return {
            'id': cid,
            'provider': 'antigravity',
            'alreadyPresent': True,
            'note': 'Der Chat ist bereits vorhanden. Antigravity bei Bedarf neu starten.',
        }

    created = []
    try:
        annotation_src = source / 'annotations.pbtxt'
        if annotation_src.is_file() and not annotation_src.is_symlink():
            ann_dir = AGY_DIR / 'annotations'
            ann_dir.mkdir(parents=True, exist_ok=True)
            ann_dst = ann_dir / f'{cid}.pbtxt'
            if not os.path.lexists(ann_dst):
                with tempfile.TemporaryDirectory(prefix='.agy-restore-', dir=ann_dir) as tmp:
                    stage_ann = Path(tmp) / ann_dst.name
                    shutil.copy2(annotation_src, stage_ann)
                    os.rename(stage_ann, ann_dst)
                created.append(ann_dst)

        brain_src = source / 'brain'
        if brain_src.is_dir() and not brain_src.is_symlink():
            brain_dir = AGY_DIR / 'brain'
            brain_dir.mkdir(parents=True, exist_ok=True)
            brain_dst = brain_dir / cid
            if not os.path.lexists(brain_dst):
                with tempfile.TemporaryDirectory(prefix='.agy-restore-', dir=brain_dir) as tmp:
                    stage_brain = Path(tmp) / brain_dst.name
                    shutil.copytree(brain_src, stage_brain, symlinks=True)
                    os.rename(stage_brain, brain_dst)
                created.append(brain_dst)

        conv_dir.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(prefix='.agy-restore-', dir=conv_dir) as tmp:
            stage_db = Path(tmp) / target_db.name
            shutil.copy2(db_file, stage_db)
            if not sqlite_integrity_ok(stage_db):
                fail('Die kopierte Antigravity-Datenbank ist beschädigt.')
            os.rename(stage_db, target_db)
        created.append(target_db)
    except BaseException:
        for path in reversed(created):
            try:
                if path.is_dir() and not path.is_symlink():
                    shutil.rmtree(path)
                elif os.path.lexists(path):
                    path.unlink()
            except OSError:
                pass
        raise

    return {
        'id': cid,
        'provider': 'antigravity',
        'alreadyPresent': False,
        'note': 'Starte Google Antigravity bei Bedarf neu, damit der Chat in der Übersicht erscheint.',
    }


def _extract_claude_text(message_obj):
    if not isinstance(message_obj, dict):
        return ''
    content = message_obj.get('content', '')
    if isinstance(content, str):
        return content.strip()
    if isinstance(content, list):
        parts = []
        for item in content:
            if isinstance(item, str):
                parts.append(item)
            elif isinstance(item, dict) and item.get('type') == 'text' and isinstance(item.get('text'), str):
                parts.append(item['text'])
        return '\n'.join(parts).strip()
    return ''


def _parse_claude_jsonl(path):
    session_id = path.stem
    cwd = ''
    first_user = ''
    last_ts = ''
    messages = []
    with path.open('r', encoding='utf-8', errors='replace') as fh:
        for raw_line in fh:
            raw_line = raw_line.strip()
            if not raw_line:
                continue
            try:
                rec = json.loads(raw_line)
            except ValueError:
                continue
            if not isinstance(rec, dict):
                continue
            sid = rec.get('sessionId') or rec.get('session_id')
            if isinstance(sid, str) and sid.strip():
                session_id = sid.strip()
            if not cwd and isinstance(rec.get('cwd'), str) and rec['cwd'].strip():
                cwd = rec['cwd'].strip()
            ts = rec.get('timestamp')
            if isinstance(ts, str) and ts.strip():
                last_ts = ts.strip()
            rec_type = rec.get('type')
            if rec_type in ('user', 'assistant'):
                text = _extract_claude_text(rec.get('message'))
                if text:
                    if rec_type == 'user' and not first_user:
                        first_user = text
                    messages.append((rec_type, text))
    return session_id, cwd, first_user, last_ts, messages


def list_claude():
    roots = [CLAUDE_PROJECTS, CLAUDE_APP_SESSIONS]
    chats = []
    seen = set()
    for root in roots:
        if not root.is_dir():
            continue
        for path in sorted(root.rglob('*.jsonl')):
            if not path.is_file() or path.is_symlink():
                continue
            try:
                sid, cwd, first_user, last_ts, messages = _parse_claude_jsonl(path)
            except OSError:
                continue
            if not messages:
                continue
            if sid in seen:
                continue
            seen.add(sid)
            title = ' '.join(first_user.split())[:90] if first_user else f'Claude-Chat {sid[:8]}'
            mtime = datetime.datetime.fromtimestamp(path.stat().st_mtime, tz=datetime.timezone.utc).isoformat()
            chats.append({
                'id': sid,
                'provider': 'claude',
                'title': title,
                'project': cwd,
                'date': normalize_iso(last_ts) if last_ts else mtime,
                'isArchived': False,
                'sourcePath': str(path),
            })
    chats.sort(key=lambda c: c['date'], reverse=True)
    return chats


def _encode_claude_project_dir(cwd):
    if not cwd or not str(cwd).strip():
        return 'imported'
    encoded = re.sub(r'[^A-Za-z0-9-]', '-', str(cwd).strip())
    return encoded or 'imported'


def backup_claude(source_file, dest_dir, include_markdown):
    src = Path(source_file).expanduser().resolve()
    if not src.is_file() or src.suffix != '.jsonl':
        fail('Die Claude-Sitzungsdatei wurde nicht gefunden oder ist ungültig.')
    dest = Path(dest_dir).expanduser()
    ensure_outside(dest, [CLAUDE_DIR, CLAUDE_APP_SUPPORT])
    sid, cwd, first_user, last_ts, messages = _parse_claude_jsonl(src)
    if not SAFE_ID_RE.fullmatch(sid):
        sid = src.stem
    title = ' '.join(first_user.split())[:90] if first_user else f'Claude-Chat {sid[:8]}'
    rel_project_dir = ''
    try:
        rel_project_dir = src.parent.relative_to(CLAUDE_PROJECTS.resolve()).as_posix()
    except ValueError:
        rel_project_dir = _encode_claude_project_dir(cwd)

    stamp = datetime.datetime.now().strftime('%Y-%m-%d')
    folder_name = f'{stamp}-{slugify(title, "claude-chat")}-{sid[:8]}'
    dest.mkdir(parents=True, exist_ok=True)
    target = dest / folder_name
    counter = 2
    while target.exists():
        target = dest / f'{folder_name}-{counter}'
        counter += 1
    target.mkdir(mode=0o700)
    try:
        shutil.copy2(src, target / src.name)
        manifest = {
            'format': 'claude-chat-v1',
            'provider': 'claude',
            'id': sid,
            'title': title,
            'project': cwd,
            'date': normalize_iso(last_ts) if last_ts else datetime.datetime.now(datetime.timezone.utc).isoformat(),
            'relativeProjectDir': rel_project_dir,
            'filename': src.name,
        }
        (target / CLAUDE_MANIFEST).write_text(json.dumps(manifest, ensure_ascii=False, indent=2), encoding='utf-8')
        if include_markdown:
            lines = [f'# {title}', '', '- Anbieter: Claude', f'- ID: `{sid}`', '']
            for role, text in messages:
                heading = 'Nutzer' if role == 'user' else 'Claude'
                lines.extend([f'## {heading}', '', text, ''])
            (target / f'{slugify(title, "chat")}.md').write_text('\n'.join(lines).rstrip() + '\n', encoding='utf-8')
    except BaseException:
        shutil.rmtree(target, ignore_errors=True)
        raise
    return {'id': sid, 'provider': 'claude', 'folder': str(target)}


def restore_claude(source_path):
    source = Path(source_path).expanduser()
    if source.is_dir():
        manifest_file = source / CLAUDE_MANIFEST
        if not manifest_file.is_file():
            fail('Im Sicherungsordner fehlt claude-chat-backup.json.')
        manifest = json.loads(manifest_file.read_text(encoding='utf-8'))
        filename = str(manifest.get('filename') or '').strip()
        rel_dir = str(manifest.get('relativeProjectDir') or 'imported').strip()
        sid = str(manifest.get('id') or '').strip()
        if not filename or '/' in filename or '..' in rel_dir.split('/'):
            fail('Das Claude-Sicherungs-Manifest ist ungültig.')
        src_file = source / filename
        if not src_file.is_file():
            fail('Die Claude-Sitzungsdatei fehlt im Sicherungsordner.')
    elif source.is_file() and source.suffix == '.jsonl':
        src_file = source
        sibling_manifest = source.parent / CLAUDE_MANIFEST
        used_manifest = False
        if sibling_manifest.is_file():
            try:
                manifest = json.loads(sibling_manifest.read_text(encoding='utf-8'))
            except (OSError, ValueError):
                manifest = None
            if isinstance(manifest, dict) and str(manifest.get('filename') or '').strip() == source.name:
                filename = source.name
                rel_dir = str(manifest.get('relativeProjectDir') or 'imported').strip()
                sid = str(manifest.get('id') or '').strip()
                if '/' in filename or '..' in rel_dir.split('/'):
                    fail('Das Claude-Sicherungs-Manifest ist ungültig.')
                used_manifest = True
        if not used_manifest:
            sid, cwd, _, _, messages = _parse_claude_jsonl(src_file)
            if not messages:
                fail('Die Datei enthält keine erkennbaren Claude-Nachrichten.')
            filename = src_file.name
            rel_dir = _encode_claude_project_dir(cwd)
            if '/' in rel_dir or '..' in rel_dir.split('/'):
                fail('Ungültiger Projektordner aus der Claude-Sitzungsdatei.')
    else:
        fail('Bitte einen Claude-Sicherungsordner oder eine .jsonl-Datei auswählen.')

    target_dir = (CLAUDE_PROJECTS / rel_dir).resolve()
    if CLAUDE_PROJECTS.resolve() not in target_dir.parents and target_dir != CLAUDE_PROJECTS.resolve():
        fail('Ungültiges Wiederherstellungsziel für Claude.')
    target_file = target_dir / filename
    if os.path.lexists(target_file):
        return {
            'id': sid,
            'provider': 'claude',
            'alreadyPresent': True,
            'note': 'Der Chat ist bereits vorhanden.',
        }
    target_dir.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='.claude-restore-', dir=target_dir) as tmp:
        stage = Path(tmp) / filename
        shutil.copy2(src_file, stage)
        os.rename(stage, target_file)
    return {
        'id': sid,
        'provider': 'claude',
        'alreadyPresent': False,
        'note': 'Starte Claude Code bei Bedarf neu, damit der Chat geladen wird.',
    }


def main(argv):
    if len(argv) < 2:
        fail('Aufruf unvollständig.')
    action = argv[0]
    if action == 'list' and len(argv) == 2:
        provider = argv[1]
        if provider == 'antigravity':
            return list_antigravity()
        if provider == 'claude':
            return list_claude()
        fail(f'Unbekannter Anbieter: {provider}')
    if action == 'backup' and len(argv) in (4, 5):
        provider, ref, dest = argv[1], argv[2], argv[3]
        include_md = len(argv) == 5 and argv[4] == '--markdown'
        if len(argv) == 5 and not include_md:
            fail('Unbekannte Option.')
        if provider == 'antigravity':
            return backup_antigravity(ref, dest, include_md)
        if provider == 'claude':
            return backup_claude(ref, dest, include_md)
        fail(f'Unbekannter Anbieter: {provider}')
    if action == 'backup-batch' and len(argv) >= 5:
        provider, dest = argv[1], argv[2]
        if '--' not in argv[3:]:
            fail('Referenzliste fehlt.')
        sep = argv.index('--', 3)
        options = argv[3:sep]
        refs = argv[sep + 1:]
        if not refs:
            fail('Keine Chats zum Sichern übergeben.')
        include_md = options == ['--markdown']
        if options and not include_md:
            fail('Unbekannte Option.')
        if provider == 'antigravity':
            summaries = _agy_summary_map()
            return [backup_antigravity(ref, dest, include_md, summaries=summaries) for ref in refs]
        if provider == 'claude':
            return [backup_claude(ref, dest, include_md) for ref in refs]
        fail(f'Unbekannter Anbieter: {provider}')
    if action == 'restore' and len(argv) == 3:
        provider, source = argv[1], argv[2]
        if provider == 'antigravity':
            return restore_antigravity(source)
        if provider == 'claude':
            return restore_claude(source)
        fail(f'Unbekannter Anbieter: {provider}')
    fail('Unbekannte Aktion.')


if __name__ == '__main__':
    try:
        output = main(sys.argv[1:])
        print(json.dumps(output, ensure_ascii=False))
    except Exception as exc:
        print(str(exc), file=sys.stderr)
        sys.exit(1)
