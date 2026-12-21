#!/usr/bin/env python3
"""Isolated stdlib unit tests for Agent Restore Python scripts."""
import importlib.util
import json
import os
import sqlite3
import stat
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


if __name__ == '__main__':
    unittest.main()
