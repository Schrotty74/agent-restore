#!/usr/bin/env python3
"""Isolated stdlib unit tests for Agent Restore Python scripts."""
import importlib.util
import json
import os
import shutil
import sqlite3
import stat
import subprocess
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path
from unittest import mock

SCRIPTS_DIR = Path(__file__).resolve().parent
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))


def load_module(name, filename):
    spec = importlib.util.spec_from_file_location(name, SCRIPTS_DIR / filename)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


ai_chat = load_module('ai_chat_helper', 'ai-chat-helper.py')
backup_mod = load_module('alle_codex_mcp_backups', 'alle-codex-mcp-backups.py')
restore_mod = load_module('codex_einzeln_wiederherstellen', 'codex-einzeln-wiederherstellen.py')


class TestAIChatHelper(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix='test-ai-chat-')
        self.root = Path(self.tmp.name)
        self.agy = self.root / '.gemini/antigravity'
        self.claude_projects = self.root / '.claude/projects'
        self.claude_app = self.root / 'Library/Application Support/Claude/claude-code-sessions'
        self.dest = self.root / 'backups'
        (self.agy / 'conversations').mkdir(parents=True)
        (self.agy / 'annotations').mkdir(parents=True)
        self.claude_projects.mkdir(parents=True)
        self.claude_app.mkdir(parents=True)
        self.dest.mkdir(parents=True)

    def tearDown(self):
        self.tmp.cleanup()

    def _create_agy_db(self, cid, title='Test'):
        db = self.agy / 'conversations' / f'{cid}.db'
        conn = sqlite3.connect(str(db))
        conn.execute('CREATE TABLE msgs (id INTEGER PRIMARY KEY, body TEXT)')
        conn.execute('INSERT INTO msgs (body) VALUES (?)', (title,))
        conn.commit()
        conn.close()
        return db

    def test_agy_is_archived_edge_cases(self):
        ann = self.agy / 'annotations'
        cases = [
            ('c1', 'archived:true', True),
            ('c2', 'title:"Test" archived: true last_user_view_time:{seconds:1}', True),
            ('c3', 'archived:false', False),
            ('c4', 'title:"archived:true" last_user_view_time:{seconds:1}', False),
            ('c5', None, False),
        ]
        with mock.patch.object(ai_chat, 'AGY_DIR', self.agy):
            for cid, text, expected in cases:
                if text is not None:
                    (ann / f'{cid}.pbtxt').write_text(text, encoding='utf-8')
                self.assertEqual(ai_chat._agy_is_archived(cid), expected, cid)

    def test_agy_backup_batch_and_restore(self):
        cid1 = '11111111-1111-1111-1111-111111111111'
        cid2 = '22222222-2222-2222-2222-222222222222'
        self._create_agy_db(cid1, 'Chat 1')
        self._create_agy_db(cid2, 'Chat 2')
        (self.agy / 'annotations' / f'{cid2}.pbtxt').write_text('archived:true', encoding='utf-8')

        with mock.patch.object(ai_chat, 'AGY_DIR', self.agy):
            listed = ai_chat.list_antigravity()
            by_id = {c['id']: c for c in listed}
            self.assertFalse(by_id[cid1]['isArchived'])
            self.assertTrue(by_id[cid2]['isArchived'])

            results = ai_chat.main(['backup-batch', 'antigravity', str(self.dest), '--', cid1, cid2])
            self.assertEqual(len(results), 2)

            # Remove cid2 and restore from backup folder
            (self.agy / 'conversations' / f'{cid2}.db').unlink()
            (self.agy / 'annotations' / f'{cid2}.pbtxt').unlink()
            restored = ai_chat.restore_antigravity(results[1]['folder'])
            self.assertFalse(restored['alreadyPresent'])
            self.assertTrue((self.agy / 'conversations' / f'{cid2}.db').is_file())
            self.assertTrue(ai_chat._agy_is_archived(cid2))

    def test_claude_backup_restore_and_path_encoding(self):
        session_dir = self.claude_app / 'proj'
        session_dir.mkdir(parents=True)
        src = session_dir / 'session-1.jsonl'
        records = [
            {'type': 'user', 'sessionId': 'session-1', 'cwd': '/Users/demo/My Project', 'timestamp': '2026-12-20T10:00:00Z', 'message': {'content': 'Hello'}},
            {'type': 'assistant', 'sessionId': 'session-1', 'timestamp': '2026-12-20T10:01:00Z', 'message': {'content': 'Hi'}},
        ]
        src.write_text('\n'.join(json.dumps(r) for r in records) + '\n', encoding='utf-8')

        with mock.patch.object(ai_chat, 'CLAUDE_DIR', self.root / '.claude'), \
             mock.patch.object(ai_chat, 'CLAUDE_PROJECTS', self.claude_projects), \
             mock.patch.object(ai_chat, 'CLAUDE_APP_SUPPORT', self.root / 'Library/Application Support/Claude'), \
             mock.patch.object(ai_chat, 'CLAUDE_APP_SESSIONS', self.claude_app):
            res = ai_chat.backup_claude(str(src), str(self.dest), include_markdown=True)
            folder = Path(res['folder'])
            manifest = json.loads((folder / ai_chat.CLAUDE_MANIFEST).read_text(encoding='utf-8'))
            self.assertEqual(manifest['relativeProjectDir'], '-Users-demo-My-Project')

            restored = ai_chat.restore_claude(str(folder))
            self.assertFalse(restored['alreadyPresent'])
            expected_file = self.claude_projects / '-Users-demo-My-Project' / 'session-1.jsonl'
            self.assertTrue(expected_file.is_file())

    def test_claude_list_excludes_subagents_maps_archived_and_sorts_newest_first(self):
        proj_dir = self.claude_projects / '-Users-demo-App'
        proj_dir.mkdir(parents=True)

        # Older active chat with a subagent file that shares the same sessionId
        old_sid = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'
        main_old = proj_dir / f'{old_sid}.jsonl'
        main_old.write_text(
            json.dumps({'type': 'user', 'sessionId': old_sid, 'cwd': '/Users/demo/App', 'timestamp': '2026-12-20T08:00:00Z', 'message': {'content': 'Main old prompt'}}) + '\n' +
            json.dumps({'type': 'assistant', 'sessionId': old_sid, 'timestamp': '2026-12-20T08:01:00Z', 'message': {'content': 'Main old reply'}}) + '\n',
            encoding='utf-8',
        )
        sub_dir = proj_dir / old_sid / 'subagents'
        sub_dir.mkdir(parents=True)
        (sub_dir / 'agent-1.jsonl').write_text(
            json.dumps({'type': 'user', 'sessionId': old_sid, 'timestamp': '2026-12-20T09:00:00Z', 'message': {'content': 'Subagent prompt'}}) + '\n',
            encoding='utf-8',
        )

        # Newer archived chat
        new_sid = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb'
        main_new = proj_dir / f'{new_sid}.jsonl'
        main_new.write_text(
            json.dumps({'type': 'user', 'sessionId': new_sid, 'cwd': '/Users/demo/App', 'timestamp': '2026-12-22T10:00:00Z', 'message': {'content': 'New archived prompt'}}) + '\n',
            encoding='utf-8',
        )

        # Desktop metadata
        meta_dir = self.claude_app / 'acct/org'
        meta_dir.mkdir(parents=True)
        (meta_dir / 'local_1.json').write_text(json.dumps({
            'cliSessionId': old_sid,
            'isArchived': False,
            'title': 'Active Desktop Title',
            'lastActivityAt': 1797753700000,
        }), encoding='utf-8')
        (meta_dir / 'local_2.json').write_text(json.dumps({
            'cliSessionId': new_sid,
            'isArchived': True,
            'title': 'Archived Desktop Title',
            'lastActivityAt': 1797933600000,
        }), encoding='utf-8')

        with mock.patch.object(ai_chat, 'CLAUDE_DIR', self.root / '.claude'), \
             mock.patch.object(ai_chat, 'CLAUDE_PROJECTS', self.claude_projects), \
             mock.patch.object(ai_chat, 'CLAUDE_APP_SUPPORT', self.root / 'Library/Application Support/Claude'), \
             mock.patch.object(ai_chat, 'CLAUDE_APP_SESSIONS', self.claude_app):
            chats = ai_chat.list_claude()
            self.assertEqual([c['id'] for c in chats], [new_sid, old_sid])
            self.assertTrue(chats[0]['isArchived'])
            self.assertEqual(chats[0]['title'], 'Archived Desktop Title')
            self.assertFalse(chats[1]['isArchived'])
            self.assertEqual(chats[1]['title'], 'Active Desktop Title')
            self.assertEqual(Path(chats[1]['sourcePath']).resolve(), main_old.resolve())

    def test_claude_backup_and_restore_includes_sidecar_dir(self):
        proj_dir = self.claude_projects / '-Users-demo-App'
        proj_dir.mkdir(parents=True)
        sid = 'cccccccc-cccc-cccc-cccc-cccccccccccc'
        src = proj_dir / f'{sid}.jsonl'
        src.write_text(
            json.dumps({'type': 'user', 'sessionId': sid, 'cwd': '/Users/demo/App', 'timestamp': '2026-12-23T05:00:00Z', 'message': {'content': 'Hello'}}) + '\n',
            encoding='utf-8',
        )
        sidecar = proj_dir / sid
        (sidecar / 'subagents').mkdir(parents=True)
        (sidecar / 'tool-results').mkdir(parents=True)
        (sidecar / 'custom-title.json').write_text('{"customTitle":"Custom Chat"}', encoding='utf-8')
        (sidecar / 'subagents/child.jsonl').write_text('{"type":"user"}\n', encoding='utf-8')
        (sidecar / 'tool-results/out.txt').write_text('result', encoding='utf-8')

        with mock.patch.object(ai_chat, 'CLAUDE_DIR', self.root / '.claude'), \
             mock.patch.object(ai_chat, 'CLAUDE_PROJECTS', self.claude_projects), \
             mock.patch.object(ai_chat, 'CLAUDE_APP_SUPPORT', self.root / 'Library/Application Support/Claude'), \
             mock.patch.object(ai_chat, 'CLAUDE_APP_SESSIONS', self.claude_app):
            res = ai_chat.backup_claude(str(src), str(self.dest), include_markdown=False)
            folder = Path(res['folder'])
            manifest = json.loads((folder / ai_chat.CLAUDE_MANIFEST).read_text(encoding='utf-8'))
            self.assertEqual(manifest['sessionDir'], sid)
            self.assertEqual(manifest['title'], 'Custom Chat')
            self.assertTrue((folder / sid / 'subagents/child.jsonl').is_file())
            self.assertTrue((folder / sid / 'tool-results/out.txt').is_file())

            # Remove original and restore
            src.unlink()
            import shutil
            shutil.rmtree(sidecar)
            restored = ai_chat.restore_claude(str(folder))
            self.assertFalse(restored['alreadyPresent'])
            self.assertTrue(src.is_file())
            self.assertTrue((sidecar / 'subagents/child.jsonl').is_file())
            self.assertTrue((sidecar / 'tool-results/out.txt').is_file())

    def test_claude_backup_and_restore_desktop_local_json_no_overwrite(self):
        proj_dir = self.claude_projects / '-Users-demo-App'
        proj_dir.mkdir(parents=True)
        sid = 'dddddddd-dddd-dddd-dddd-dddddddddddd'
        src = proj_dir / f'{sid}.jsonl'
        src.write_text(
            json.dumps({'type': 'user', 'sessionId': sid, 'cwd': '/Users/demo/App', 'timestamp': '2026-12-23T05:00:00Z', 'message': {'content': 'Hello'}}) + '\n',
            encoding='utf-8',
        )
        meta_dir = self.claude_app / 'acct/org'
        meta_dir.mkdir(parents=True)
        meta_file = meta_dir / 'local_demo.json'
        meta_file.write_text(json.dumps({
            'cliSessionId': sid,
            'isArchived': False,
            'title': 'Desktop Chat',
            'lastActivityAt': 1798002011031,
        }), encoding='utf-8')

        with mock.patch.object(ai_chat, 'CLAUDE_DIR', self.root / '.claude'), \
             mock.patch.object(ai_chat, 'CLAUDE_PROJECTS', self.claude_projects), \
             mock.patch.object(ai_chat, 'CLAUDE_APP_SUPPORT', self.root / 'Library/Application Support/Claude'), \
             mock.patch.object(ai_chat, 'CLAUDE_APP_SESSIONS', self.claude_app):
            res = ai_chat.backup_claude(str(src), str(self.dest), include_markdown=False)
            folder = Path(res['folder'])
            manifest = json.loads((folder / ai_chat.CLAUDE_MANIFEST).read_text(encoding='utf-8'))
            self.assertEqual(manifest['desktopSessionFile'], 'local_demo.json')
            self.assertEqual(manifest['desktopSessionRelPath'], 'acct/org/local_demo.json')
            self.assertTrue((folder / 'local_demo.json').is_file())

            # Full restore when local_demo.json is missing
            src.unlink()
            meta_file.unlink()
            restored = ai_chat.restore_claude(str(folder))
            self.assertFalse(restored['alreadyPresent'])
            self.assertTrue(meta_file.is_file())
            self.assertEqual(json.loads(meta_file.read_text(encoding='utf-8'))['title'], 'Desktop Chat')

            # Existing local_demo.json must NOT be overwritten
            src.unlink()
            meta_file.write_text(json.dumps({'cliSessionId': sid, 'title': 'Existing Desktop'}), encoding='utf-8')
            restored2 = ai_chat.restore_claude(str(folder))
            self.assertFalse(restored2['alreadyPresent'])
            self.assertEqual(json.loads(meta_file.read_text(encoding='utf-8'))['title'], 'Existing Desktop')

    def test_claude_scratch_workspace_backup_restore_and_missing_project_note(self):
        scratch_root = self.root / 'Library/Application Support/Claude/scratch-workspaces'
        scratch_dir = scratch_root / 'acct/org/scratch-2026-12-23-demo'
        scratch_dir.mkdir(parents=True)
        (scratch_dir / 'notes.txt').write_text('scratch content', encoding='utf-8')

        proj_dir = self.claude_projects / '-Users-demo-scratch'
        proj_dir.mkdir(parents=True)
        sid = 'eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee'
        src = proj_dir / f'{sid}.jsonl'
        src.write_text(
            json.dumps({'type': 'user', 'sessionId': sid, 'cwd': str(scratch_dir), 'timestamp': '2026-12-23T06:00:00Z', 'message': {'content': 'Scratch'}}) + '\n',
            encoding='utf-8',
        )

        missing_cwd = str(self.root / 'nonexistent-project-dir')
        sid_missing = 'ffffffff-ffff-ffff-ffff-ffffffffffff'
        src_missing = proj_dir / f'{sid_missing}.jsonl'
        src_missing.write_text(
            json.dumps({'type': 'user', 'sessionId': sid_missing, 'cwd': missing_cwd, 'timestamp': '2026-12-23T06:01:00Z', 'message': {'content': 'Missing'}}) + '\n',
            encoding='utf-8',
        )

        with mock.patch.object(ai_chat, 'CLAUDE_DIR', self.root / '.claude'), \
             mock.patch.object(ai_chat, 'CLAUDE_PROJECTS', self.claude_projects), \
             mock.patch.object(ai_chat, 'CLAUDE_APP_SUPPORT', self.root / 'Library/Application Support/Claude'), \
             mock.patch.object(ai_chat, 'CLAUDE_APP_SESSIONS', self.claude_app), \
             mock.patch.object(ai_chat, 'CLAUDE_SCRATCH_WORKSPACES', scratch_root):
            res = ai_chat.backup_claude(str(src), str(self.dest), include_markdown=False)
            folder = Path(res['folder'])
            self.assertTrue((folder / 'scratch-workspace/notes.txt').is_file())

            # Remove scratch workspace and restore it
            import shutil
            src.unlink()
            shutil.rmtree(scratch_dir)
            ai_chat.restore_claude(str(folder))
            self.assertEqual((scratch_dir / 'notes.txt').read_text(encoding='utf-8'), 'scratch content')

            # Existing scratch workspace must NOT be overwritten
            src.unlink()
            (scratch_dir / 'notes.txt').write_text('keep existing', encoding='utf-8')
            ai_chat.restore_claude(str(folder))
            self.assertEqual((scratch_dir / 'notes.txt').read_text(encoding='utf-8'), 'keep existing')

            # Normal missing project folder triggers note in restore result
            res_m = ai_chat.backup_claude(str(src_missing), str(self.dest), include_markdown=False)
            src_missing.unlink()
            restored_m = ai_chat.restore_claude(res_m['folder'])
            self.assertIn(missing_cwd, restored_m['note'])


class TestBackupAndRestoreScripts(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix='test-backup-restore-')
        self.home = Path(self.tmp.name) / 'home'
        self.stage = Path(self.tmp.name) / 'stage'
        self.backups = Path(self.tmp.name) / 'backups'
        self.home.mkdir()
        self.stage.mkdir()
        self.backups.mkdir()

    def tearDown(self):
        self.tmp.cleanup()

    def test_copy_item_tree_normalizes_internal_symlinks_and_ignores_junk(self):
        src = self.home / '.codex/plugins'
        real_dir = src / 'cache/vendor/chrome/26.1'
        real_dir.mkdir(parents=True)
        (real_dir / 'plugin.json').write_text('{}', encoding='utf-8')
        (real_dir / '.DS_Store').write_text('junk', encoding='utf-8')
        (real_dir / '__pycache__').mkdir()
        (real_dir / '__pycache__/mod.pyc').write_text('junk', encoding='utf-8')
        (real_dir / 'node_modules').mkdir()
        (real_dir / 'node_modules/pkg.js').write_text('runtime', encoding='utf-8')
        latest = src / 'cache/vendor/chrome/latest'
        latest.symlink_to(real_dir.resolve())

        target = self.stage / 'plugins'
        backup_mod._copy_item_tree(src, target)

        self.assertTrue((target / 'cache/vendor/chrome/26.1/plugin.json').is_file())
        self.assertFalse((target / 'cache/vendor/chrome/26.1/.DS_Store').exists())
        self.assertFalse((target / 'cache/vendor/chrome/26.1/__pycache__').exists())
        self.assertTrue((target / 'cache/vendor/chrome/26.1/node_modules/pkg.js').is_file())
        staged_link = target / 'cache/vendor/chrome/latest'
        self.assertTrue(staged_link.is_symlink())
        self.assertEqual(os.readlink(staged_link), '26.1')

    def test_old_codex_and_provider_backups_sorting(self):
        for name, inner in (
            ('codex sicherung 2026-01-01 10-00-00.zip', 'codex sicherung/.codex/AGENTS.md'),
            ('codex sicherung 2026-02-01 10-00-00.zip', 'codex sicherung/Users/demo/.codex/AGENTS.md'),
            ('codex sicherung 2026-03-01 10-00-00.zip', 'codex sicherung/unrelated.txt'),
        ):
            with zipfile.ZipFile(self.backups / name, 'w') as z:
                z.writestr(inner, 'ok')
        found = backup_mod.old_codex_backups(self.backups)
        self.assertEqual([p.name for p in found], [
            'codex sicherung 2026-01-01 10-00-00.zip',
            'codex sicherung 2026-02-01 10-00-00.zip',
        ])

    def _add_symlink(self, zf, name, target):
        info = zipfile.ZipInfo(name)
        info.create_system = 3
        info.external_attr = (stat.S_IFLNK | 0o777) << 16
        zf.writestr(info, target)

    def test_restore_handles_safe_internal_and_legacy_absolute_symlinks(self):
        zip_path = self.backups / 'codex.zip'
        with zipfile.ZipFile(zip_path, 'w') as z:
            z.writestr('codex sicherung/.codex/AGENTS.md', 'rules')
            z.writestr('codex sicherung/.codex/plugins/cache/v/c/26.1/file.txt', 'data')
            self._add_symlink(z, 'codex sicherung/.codex/plugins/cache/v/c/latest', '26.1')
            self._add_symlink(
                z,
                'codex sicherung/.codex/plugins/cache/v/c/legacy',
                '/Users/olduser/.codex/plugins/cache/v/c/26.1',
            )

        with mock.patch.object(Path, 'home', return_value=self.home), zipfile.ZipFile(zip_path) as z:
            provider, root = restore_mod._detect_archive(z.namelist())
            self.assertEqual((provider, root), ('codex', 'codex sicherung/'))
            restore_mod.restore(z, '.codex/plugins', provider=provider, root=root, allow_group=True)
            latest = self.home / '.codex/plugins/cache/v/c/latest'
            legacy = self.home / '.codex/plugins/cache/v/c/legacy'
            self.assertTrue(latest.is_symlink())
            self.assertTrue(legacy.is_symlink())
            self.assertEqual((latest / 'file.txt').read_text(encoding='utf-8'), 'data')
            self.assertEqual((legacy / 'file.txt').read_text(encoding='utf-8'), 'data')

    def test_restore_rejects_escaping_symlink_and_traversal(self):
        zip_escape = self.backups / 'escape.zip'
        with zipfile.ZipFile(zip_escape, 'w') as z:
            z.writestr('codex sicherung/.codex/plugins/a/file.txt', 'data')
            self._add_symlink(z, 'codex sicherung/.codex/plugins/a/bad', '/etc/passwd')
        with mock.patch.object(Path, 'home', return_value=self.home), zipfile.ZipFile(zip_escape) as z:
            with self.assertRaises(ValueError):
                restore_mod.restore(z, '.codex/plugins', provider='codex', root='codex sicherung/', allow_group=True)

        zip_rel_escape = self.backups / 'rel-escape.zip'
        with zipfile.ZipFile(zip_rel_escape, 'w') as z:
            z.writestr('codex sicherung/.codex/plugins/a/file.txt', 'data')
            self._add_symlink(z, 'codex sicherung/.codex/plugins/a/bad', '../../outside')
        with mock.patch.object(Path, 'home', return_value=self.home), zipfile.ZipFile(zip_rel_escape) as z:
            with self.assertRaises(ValueError):
                restore_mod.restore(z, '.codex/plugins', provider='codex', root='codex sicherung/', allow_group=True)

    def test_restore_all_rolls_back_on_error(self):
        dest_agents = self.home / '.codex/AGENTS.md'
        dest_agents.parent.mkdir(parents=True)
        dest_agents.write_text('original-agents', encoding='utf-8')

        zip_path = self.backups / 'rollback.zip'
        with zipfile.ZipFile(zip_path, 'w') as z:
            z.writestr('codex sicherung/.codex/AGENTS.md', 'new-agents')
            z.writestr('codex sicherung/.codex/config.toml', 'cfg = 1')
            z.writestr('codex sicherung/.codex/hooks.json', '{}')
            z.writestr('codex sicherung/.agents/.skill-lock.json', '{}')
            z.writestr('codex sicherung/.codex/skills/demo/SKILL.md', 'skill')
            z.writestr('codex sicherung/.codex/plugins/p/file.txt', 'plugin')
            self._add_symlink(z, 'codex sicherung/.codex/plugins/p/evil', '/etc/passwd')

        with mock.patch.object(Path, 'home', return_value=self.home), zipfile.ZipFile(zip_path) as z:
            with self.assertRaises(RuntimeError):
                restore_mod.restore_all(z, provider='codex', root='codex sicherung/', include_monitor=False)
        self.assertEqual(dest_agents.read_text(encoding='utf-8'), 'original-agents')
        self.assertFalse((self.home / '.codex/config.toml').exists())

    @unittest.skipUnless(shutil.which('node'), 'node fehlt')
    def test_mail_restore_reads_manifest_with_cr_filename(self):
        (self.stage / 'a').write_text('a', encoding='utf-8')
        (self.stage / 'z').mkdir()
        (self.stage / 'z/Icon\r').write_text('icon', encoding='utf-8')  # letzte Zeile der Liste
        backup_mod.manifest(self.stage)
        mjs = (SCRIPTS_DIR.parent / 'MCP-Wiederherstellung/MCP.AppleMail/wiederherstellen.mjs').read_text(encoding='utf-8')
        lines = [l for l in mjs.split('\n') if 'MANIFEST.sha256' in l or 'const match = line.match' in l]
        script = ("const {readFileSync}=require('fs'),{join}=require('path'),mounted=process.argv[1];let n=0;\n"
                  + '\n'.join(lines) + '\nif(!match)process.exit(1);n++}console.log(n)')
        run = subprocess.run(['node', '-e', script, str(self.stage)], capture_output=True, text=True)
        self.assertEqual(run.stdout.strip(), '2', run.stderr)

    def test_ponytail_config_backup_and_restore(self):
        config = '.config/ponytail/config.json'
        for rel, text in {
            config: '{"defaultMode": "lite"}',
            '.config/ponytail/band/board.html': 'private',
            '.config/other/token': 'secret',
            '.claude/plugins/installed_plugins.json': '{"plugins": {"ponytail@ponytail": []}}',
        }.items():
            (self.home / rel).parent.mkdir(parents=True, exist_ok=True)
            (self.home / rel).write_text(text, encoding='utf-8')
        with mock.patch.object(backup_mod, 'USER_HOME', self.home):
            spec = backup_mod.PROVIDER_SPECS['claude']
            zip_path = backup_mod.build_provider_zip(
                self.stage, 'claude.zip', spec['root'], spec['items'], provider='claude')
        new_home = Path(self.tmp.name) / 'new-home'
        new_home.mkdir()
        with zipfile.ZipFile(zip_path) as z:
            self.assertEqual([n for n in z.namelist() if '/.config/' in n and n.endswith(('.json', '.html', 'token'))
                              and not n.startswith('__MACOSX/')], ['claude sicherung/' + config])
            with mock.patch.object(Path, 'home', return_value=new_home):
                restore_mod.restore_all(z, provider='claude', root='claude sicherung/', include_monitor=False)
        self.assertEqual((new_home / config).read_text(encoding='utf-8'), '{"defaultMode": "lite"}')

    def test_ponytail_config_not_restored_without_plugin(self):
        zip_path = self.backups / 'no-ponytail.zip'
        with zipfile.ZipFile(zip_path, 'w') as z:
            z.writestr('claude sicherung/.claude/CLAUDE.md', 'x')
            z.writestr('claude sicherung/.config/ponytail/config.json', '{}')
            z.writestr('claude sicherung/.claude/plugins/installed_plugins.json', '{"plugins": {}}')
        with mock.patch.object(Path, 'home', return_value=self.home), zipfile.ZipFile(zip_path) as z:
            restore_mod.restore_all(z, provider='claude', root='claude sicherung/', include_monitor=False)
        self.assertFalse((self.home / '.config').exists())

    def test_scheduled_tasks_backup_and_restore_keeps_newer_files(self):
        tasks = '.claude/scheduled-tasks'
        uploads = 'Library/Application Support/humanizer-cloud-update/uploaded.txt'
        files = {'.claude/CLAUDE.md': 'x', tasks + '/a/SKILL.md': 'a', tasks + '/b/SKILL.md': 'b', uploads: 'v1'}
        for rel, text in files.items():
            (self.home / rel).parent.mkdir(parents=True, exist_ok=True)
            (self.home / rel).write_text(text, encoding='utf-8')
        with mock.patch.object(backup_mod, 'USER_HOME', self.home):
            spec = backup_mod.PROVIDER_SPECS['claude']
            zip_path = backup_mod.build_provider_zip(
                self.stage, 'claude.zip', spec['root'], spec['items'], provider='claude')
        new_home = Path(self.tmp.name) / 'tasks-new-home'
        new_home.mkdir()

        def restore():
            with mock.patch.object(Path, 'home', return_value=new_home), zipfile.ZipFile(zip_path) as z:
                return restore_mod.restore_all(z, provider='claude', root='claude sicherung/', include_monitor=False)

        self.assertIn('neu angelegt', restore()['hint'])
        for rel, text in files.items():
            self.assertEqual((new_home / rel).read_text(), text)
        (new_home / tasks / 'a/SKILL.md').write_text('newer')
        os.utime(new_home / tasks / 'b/SKILL.md', (0, 0))
        (new_home / tasks / 'b/SKILL.md').write_text('older')
        os.utime(new_home / tasks / 'b/SKILL.md', (0, 0))
        (new_home / tasks / 'local').mkdir()
        (new_home / tasks / 'local/SKILL.md').write_text('local')
        future = os.path.getmtime(new_home / tasks / 'a/SKILL.md') + 60
        os.utime(new_home / tasks / 'a/SKILL.md', (future, future))
        restore()
        read = lambda name: (new_home / tasks / name / 'SKILL.md').read_text()
        self.assertEqual((read('a'), read('b'), read('local')), ('newer', 'b', 'local'))

    def test_restore_without_scheduled_tasks_has_no_hint(self):
        zip_path = self.backups / 'no-tasks.zip'
        with zipfile.ZipFile(zip_path, 'w') as z:
            z.writestr('claude sicherung/.claude/CLAUDE.md', 'x')
        with mock.patch.object(Path, 'home', return_value=self.home), zipfile.ZipFile(zip_path) as z:
            result = restore_mod.restore_all(z, provider='claude', root='claude sicherung/', include_monitor=False)
        self.assertNotIn('hint', result)

    def test_empty_memory_folders_are_not_backed_up_or_listed(self):
        for rel in ('.claude/projects/empty/memory', '.claude/projects/full/memory'):
            (self.home / rel).mkdir(parents=True)
        (self.home / '.claude/projects/full/memory/MEMORY.md').write_text('x')
        with mock.patch.object(backup_mod, 'USER_HOME', self.home):
            self.assertEqual([d.parent.name for d in backup_mod._claude_project_memory_dirs()], ['full'])
        root = 'claude sicherung/'
        names = [root + '.claude/projects/empty/memory/', root + '.claude/projects/full/memory/MEMORY.md']
        items = [{'id': f'.claude/projects/{n}/memory'} for n in ('empty', 'full')]
        self.assertEqual(restore_mod._without_empty_memory(items, names, root), items[1:])

    def test_claude_plugins_are_listed_once_with_their_names(self):
        zip_path = self.backups / 'plugins.zip'
        with zipfile.ZipFile(zip_path, 'w') as z:
            z.writestr('claude sicherung/.claude/plugins/installed_plugins.json',
                       '{"plugins": {"ponytail@ponytail": [], "humanizer@humanizer": []}}')
            z.writestr('claude sicherung/.claude/plugins/cache/ponytail/x', 'x')
        with mock.patch.object(Path, 'home', return_value=self.home), zipfile.ZipFile(zip_path) as z:
            items = restore_mod.available(z, provider='claude', root='claude sicherung/')
            self.assertEqual([i['label'] for i in items if i['category'] == 'plugins'],
                             ['Claude-Plugins: humanizer, ponytail'])
            restore_mod.restore(z, '.claude/plugins', provider='claude', root='claude sicherung/')
        self.assertEqual((self.home / '.claude/plugins/cache/ponytail/x').read_text(), 'x')

    def test_preview_counts_without_writing_and_finds_safety_copies(self):
        zip_path = self.backups / 'preview.zip'
        with zipfile.ZipFile(zip_path, 'w') as z:
            for rel, text in {'new': 'n', 'same': 's', 'changed': 'backup', 'newer': 'backup'}.items():
                z.writestr(zipfile.ZipInfo('claude sicherung/.claude/rules/' + rel, (2020, 1, 1, 0, 0, 0)), text)
        rules = self.home / '.claude/rules'
        rules.mkdir(parents=True)
        for rel, text in {'same': 's', 'changed': 'local', 'newer': 'local', 'only': 'o'}.items():
            (rules / rel).write_text(text)
        os.utime(rules / 'changed', (0, 0))
        with zipfile.ZipFile(zip_path) as z:
            counts = restore_mod.preview(z, 'claude sicherung/', ['.claude/rules'], self.home)
        self.assertEqual(counts, {'new': 1, 'changed': 1, 'newer': 1, 'kept': 0, 'localOnly': 1, 'same': 1})
        self.assertFalse((rules / 'new').exists())

        copy = self.home / '.claude/.rules.vor-wiederherstellung-2026-12-25-101010-000001'
        copy.mkdir()
        (self.home / '.claude/rules.vor-wiederherstellung-notes').write_text('mine')
        self.assertEqual(restore_mod.safety_copies(self.home), [str(copy)])

    def test_simulation_skips_missing_providers_only_on_request(self):
        simulate = load_module('simulate_restore', 'simulate-restore.py')
        with mock.patch('builtins.print') as out:
            self.assertEqual(simulate.main([str(self.backups), '--skip-missing']), 1)
            self.assertIn('Keine KI-Sicherung', out.call_args.args[0])
            out.reset_mock()
            self.assertEqual(simulate.main([str(self.backups)]), 1)
            self.assertEqual(out.call_count, 3)

    def test_restore_all_recreates_empty_folders(self):
        zip_path = self.backups / 'empty.zip'
        with zipfile.ZipFile(zip_path, 'w') as z:
            z.writestr('claude sicherung/.claude/rules/', '')
            z.writestr('claude sicherung/.claude/projects/demo/memory/', '')

        with mock.patch.object(Path, 'home', return_value=self.home), zipfile.ZipFile(zip_path) as z:
            result = restore_mod.restore_all(z, provider='claude', root='claude sicherung/', include_monitor=False)
        self.assertEqual(result['count'], 2)
        self.assertTrue((self.home / '.claude/rules').is_dir())
        self.assertTrue((self.home / '.claude/projects/demo/memory').is_dir())

    def test_claude_backup_strips_secrets_and_restore_preserves_login(self):
        # Create local Claude files including secrets that must NOT be backed up
        claude_dir = self.home / '.claude'
        (claude_dir / 'rules').mkdir(parents=True)
        (claude_dir / 'rules/style.md').write_text('# Rules', encoding='utf-8')
        (claude_dir / 'keybindings.json').write_text('{"save":"cmd+s"}', encoding='utf-8')
        for optional_sub in ('file-history', 'agent-memory', 'output-styles', 'workflows', 'plans'):
            d = claude_dir / optional_sub
            d.mkdir(parents=True)
            (d / 'item.txt').write_text(optional_sub, encoding='utf-8')
        mem_dir = claude_dir / 'projects/-Users-demo-App/memory'
        mem_dir.mkdir(parents=True)
        (mem_dir / 'MEMORY.md').write_text('remember this', encoding='utf-8')

        app_support = self.home / 'Library/Application Support/Claude'
        app_support.mkdir(parents=True)
        (app_support / 'config.json').write_text('{"oauth:tokenCache":"SECRET_TOKEN"}', encoding='utf-8')
        (app_support / 'claude_desktop_config.json').write_text('{"preferences":{}}', encoding='utf-8')

        (self.home / '.claude.json').write_text(json.dumps({
            'userID': 'old-user',
            'oauthAccount': {'emailAddress': 'old@example.com'},
            'mcpServers': {
                'macos-mcp': {
                    'type': 'stdio',
                    'command': '/bin/bash',
                    'env': {
                        'MACOS_MCP_MAIL_CONFIG': '/Users/demo/.config/macos-mcp/mail.json',
                        'API_TOKEN': 'TOP_SECRET',
                    },
                },
                'remote': {
                    'type': 'http',
                    'url': 'https://example.com/mcp',
                    'headers': {
                        'Authorization': 'Bearer SECRET',
                        'X-Custom': 'keep-me',
                    },
                },
            },
        }), encoding='utf-8')

        with mock.patch.object(backup_mod, 'USER_HOME', self.home):
            zip_path = backup_mod.build_provider_zip(
                self.stage,
                'claude sicherung.zip',
                'claude sicherung',
                backup_mod.PROVIDER_SPECS['claude']['items'],
                provider='claude',
            )

        with zipfile.ZipFile(zip_path) as z:
            names = set(z.namelist())
            self.assertNotIn('claude sicherung/.claude.json', names)
            self.assertNotIn('claude sicherung/Library/Application Support/Claude/config.json', names)
            self.assertIn('claude sicherung/.claude/mcp-servers-backup.json', names)
            self.assertIn('claude sicherung/.claude/rules/style.md', names)
            self.assertIn('claude sicherung/.claude/keybindings.json', names)
            self.assertIn('claude sicherung/.claude/projects/-Users-demo-App/memory/MEMORY.md', names)
            exported = json.loads(z.read('claude sicherung/.claude/mcp-servers-backup.json'))
            self.assertEqual(exported['mcpServers']['macos-mcp']['env'], {
                'MACOS_MCP_MAIL_CONFIG': '/Users/demo/.config/macos-mcp/mail.json',
            })
            self.assertEqual(exported['mcpServers']['remote']['headers'], {
                'X-Custom': 'keep-me',
            })

        # Simulate restoring onto a machine with an active Claude login
        new_home = Path(self.tmp.name) / 'new-home'
        new_home.mkdir()
        (new_home / '.claude.json').write_text(json.dumps({
            'userID': 'new-user',
            'oauthAccount': {'emailAddress': 'new@example.com'},
            'mcpServers': {'existing': {'type': 'stdio', 'command': 'foo'}},
        }), encoding='utf-8')

        with mock.patch.object(Path, 'home', return_value=new_home), zipfile.ZipFile(zip_path) as z:
            provider, root = restore_mod._detect_archive(z.namelist())
            self.assertEqual(provider, 'claude')
            restore_mod.restore_all(z, provider=provider, root=root, include_monitor=False)

        merged = json.loads((new_home / '.claude.json').read_text(encoding='utf-8'))
        self.assertEqual(merged['userID'], 'new-user')
        self.assertEqual(merged['oauthAccount']['emailAddress'], 'new@example.com')
        self.assertIn('existing', merged['mcpServers'])
        self.assertIn('macos-mcp', merged['mcpServers'])
        self.assertTrue((new_home / '.claude/rules/style.md').is_file())
        self.assertTrue((new_home / '.claude/keybindings.json').is_file())
        self.assertTrue((new_home / '.claude/projects/-Users-demo-App/memory/MEMORY.md').is_file())
        for optional_sub in ('file-history', 'agent-memory', 'output-styles', 'workflows', 'plans'):
            self.assertEqual((new_home / '.claude' / optional_sub / 'item.txt').read_text(encoding='utf-8'), optional_sub)

    def test_claude_settings_referenced_scripts_backup_and_restore(self):
        claude_dir = self.home / '.claude'
        claude_dir.mkdir(parents=True)
        status_script = claude_dir / 'ponytail-statusline.sh'
        status_script.write_text('#!/bin/bash\necho ok\n', encoding='utf-8')
        os.chmod(status_script, 0o755)
        hook_script = claude_dir / 'custom-hook.sh'
        hook_script.write_text('#!/bin/bash\necho hook\n', encoding='utf-8')
        os.chmod(hook_script, 0o755)
        (claude_dir / 'settings.json').write_text(json.dumps({
            'statusLine': {'type': 'command', 'command': f'bash "{status_script}"'},
            'hooks': {'PostToolUse': [{'hooks': [{'type': 'command', 'command': '$HOME/.claude/custom-hook.sh'}]}]},
        }), encoding='utf-8')

        with mock.patch.object(backup_mod, 'USER_HOME', self.home):
            zip_path = backup_mod.build_provider_zip(
                self.stage,
                'claude sicherung.zip',
                'claude sicherung',
                backup_mod.PROVIDER_SPECS['claude']['items'],
                provider='claude',
            )

        with zipfile.ZipFile(zip_path) as z:
            names = set(z.namelist())
            self.assertIn('claude sicherung/.claude/ponytail-statusline.sh', names)
            self.assertIn('claude sicherung/.claude/custom-hook.sh', names)

        new_home = Path(self.tmp.name) / 'claude-scripts-new-home'
        new_home.mkdir()
        with mock.patch.object(Path, 'home', return_value=new_home), zipfile.ZipFile(zip_path) as z:
            items = restore_mod.available(z, provider='claude', root='claude sicherung/')
            ids = {i['id'] for i in items}
            self.assertIn('.claude/ponytail-statusline.sh', ids)
            self.assertIn('.claude/custom-hook.sh', ids)
            restore_mod.restore_all(z, provider='claude', root='claude sicherung/', include_monitor=False)

        self.assertTrue((new_home / '.claude/ponytail-statusline.sh').is_file())
        self.assertTrue((new_home / '.claude/custom-hook.sh').is_file())
        self.assertTrue(os.access(new_home / '.claude/custom-hook.sh', os.X_OK))

    def test_codex_optional_agents_skills_backup_and_restore(self):
        for rel in ('.codex/AGENTS.md', '.codex/config.toml', '.codex/hooks.json', '.agents/.skill-lock.json'):
            p = self.home / rel
            p.parent.mkdir(parents=True, exist_ok=True)
            p.write_text('ok', encoding='utf-8')
        (self.home / '.codex/skills/demo').mkdir(parents=True)
        (self.home / '.codex/skills/demo/SKILL.md').write_text('demo', encoding='utf-8')
        (self.home / '.codex/plugins/demo').mkdir(parents=True)
        (self.home / '.codex/plugins/demo/plugin.json').write_text('{}', encoding='utf-8')
        (self.home / '.agents/skills/shared-skill').mkdir(parents=True)
        (self.home / '.agents/skills/shared-skill/SKILL.md').write_text('shared', encoding='utf-8')

        old_zip = self.backups / 'old-codex.zip'
        with zipfile.ZipFile(old_zip, 'w') as z:
            z.writestr('codex sicherung/.codex/AGENTS.md', 'old')

        with mock.patch.object(backup_mod, 'USER_HOME', self.home):
            new_zip = backup_mod.build_codex(self.stage, 'codex sicherung.zip', old_zip)

        new_home = Path(self.tmp.name) / 'codex-new-home'
        new_home.mkdir()
        with mock.patch.object(Path, 'home', return_value=new_home), zipfile.ZipFile(new_zip) as z:
            items = restore_mod.available(z, provider='codex', root='codex sicherung/')
            self.assertIn('.agents/skills/shared-skill', {i['id'] for i in items})
            restore_mod.restore_all(z, provider='codex', root='codex sicherung/', include_monitor=False)

        self.assertTrue((new_home / '.agents/skills/shared-skill/SKILL.md').is_file())


    def test_preview_rejects_path_traversal(self):
        zip_path = self.backups / 'preview-traversal.zip'
        with zipfile.ZipFile(zip_path, 'w') as z:
            z.writestr('codex sicherung/.codex/skills/../../outside.txt', 'bad')
        with zipfile.ZipFile(zip_path) as z:
            with self.assertRaises(ValueError):
                restore_mod.preview(z, 'codex sicherung/', ['.codex/skills'], self.home)


if __name__ == '__main__':
    unittest.main()
