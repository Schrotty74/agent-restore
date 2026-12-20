#!/usr/bin/env python3
"""List and selectively restore items from a Codex, Antigravity, or Claude configuration ZIP."""
import datetime, json, os, shutil, stat, subprocess, sys, tempfile, zipfile
from pathlib import Path, PurePosixPath
ROOT = 'codex sicherung/'
PROVIDER = 'codex'
FILES = {'.codex/AGENTS.md': 'AGENTS.md', '.codex/config.toml': 'config.toml', '.codex/hooks.json': 'hooks.json', '.agents/.skill-lock.json': 'Skill-Sperrdatei'}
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
CLAUDE_FILES = {
    'Library/Application Support/Claude/claude_desktop_config.json': 'Claude Desktop MCP & Config',
    'Library/Application Support/Claude/config.json': 'Claude Desktop Einstellungen',
    'Library/Application Support/Claude/plugin-list': 'Claude Desktop Plugins',
    '.claude/CLAUDE.md': 'CLAUDE.md',
    '.claude/settings.json': 'settings.json',
    '.claude/settings.local.json': 'settings.local.json',
    '.claude.json': '.claude.json',
    '.claude/hooks': 'Hooks',
    '.claude/agents': 'Agents',
    '.claude/commands': 'Commands',
}
CLAUDE_DESKTOP_SKILLS_PLUGIN = 'Library/Application Support/Claude/local-agent-mode-sessions/skills-plugin'
LEGACY_MONITOR_PLIST = 'Library/LaunchAgents/com.kevinke.codex-monitor.plist'
MONITOR_APP = 'Applications/Codex Monitor.app'
XCODE_SKILLS = 'Library/Developer/Xcode/CodingAssistant/codex/skills'
XCODE_SKILL_DIRS = (
    'Library/Developer/Xcode/CodingAssistant/codex/skills',
    'Library/Developer/Xcode/CodingAssistant/claude/skills',
    'Library/Developer/Xcode/CodingAssistant/gemini/.gemini/skills',
)
XCODE_LINKS_FILE = 'xcode-skill-links.json'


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


def read_xcode_links(z):
    try:
        item = z.getinfo(ROOT + XCODE_LINKS_FILE)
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
            if PROVIDER != 'codex' or entry not in ('humanizer', 'humanizer-de'):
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
                name not in ('humanizer', 'humanizer-de')
                or xcode_dir not in XCODE_SKILL_DIRS
                or not _is_valid_xcode_target(PROVIDER, name, target)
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
    # Run only the copy from Codex Restore, never code supplied by a backup ZIP.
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
            return ('Aktiviere Codex Monitor unter Systemeinstellungen → Allgemein → '
                    'Anmeldeobjekte & Erweiterungen → Hintergrundaktivität von Apps.')
    except (OSError, subprocess.TimeoutExpired):
        pass
    return 'Codex Monitor wurde installiert. Die Anmeldung bei macOS ist fehlgeschlagen.'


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


def _has_entry(names, selection):
 archive_root = ROOT + selection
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


def available(z):
 names = z.namelist(); result = []
 if PROVIDER == 'codex':
  display_names = {}
  for info in z.infolist():
   n=info.filename
   if not n.startswith(ROOT+'.codex/plugins/cache/') or not n.endswith('/.codex-plugin/plugin.json') or info.file_size > 100000:continue
   parts=PurePosixPath(n[len(ROOT):]).parts
   if len(parts)<7:continue
   try:
    manifest=json.loads(z.read(info));title=manifest.get('interface',{}).get('displayName')
    if isinstance(title,str) and title.strip() and len(title)<=100 and title.isprintable():
     display_names.setdefault((parts[3],parts[4]),set()).add(title.strip())
   except (ValueError,KeyError,TypeError):continue
  for p, label in FILES.items():
   if _has_entry(names, p): result.append({'id':p,'label':label,'provider':'codex','category':'files'})
  if ROOT+LEGACY_MONITOR_PLIST in names:
   result.append({'id':LEGACY_MONITOR_PLIST,'label':'Codex Monitor – alte Startkonfiguration','provider':'codex','category':'files'})
  if ROOT+MONITOR_APP+'/Contents/Info.plist' in names:
   result.append({'id':MONITOR_APP,'label':'Codex Monitor – Hintergrund-App','provider':'codex','category':'monitor'})
  for n in names:
   if not n.startswith(ROOT):continue
   p=PurePosixPath(n[len(ROOT):])
   if len(p.parts)>=3 and p.parts[:2]==('.codex','skills'):
    name=p.parts[2]
    if not name.startswith('.') and len(p.parts)>=4: result.append({'id':'.codex/skills/'+name,'label':'Skill: '+name,'provider':'codex','category':'skills'})
   if len(p.parts)>=6 and p.parts[:3]==('.codex','plugins','cache'):
    source, name = p.parts[3:5]
    if not source.startswith('.') and not name.startswith('.'):
     titles=display_names.get((source,name),set())
     title=next(iter(titles)) if len(titles)==1 else ('Unbekanntes Plugin: '+name if name.startswith('app-') else name)
     result.append({'id':'.codex/plugins/cache/'+source+'/'+name,'label':'Plugin: '+title,'provider':'codex','category':'plugins'})
 elif PROVIDER == 'antigravity':
  for p, label in ANTIGRAVITY_FILES.items():
   if _has_entry(names, p): result.append({'id':p,'label':label,'provider':'antigravity','category':'files'})
  plugin_titles = {}
  for info in z.infolist():
   n = info.filename
   if not n.startswith(ROOT + '.gemini/config/plugins/') or not n.endswith('/plugin.json') or info.file_size > 100000:
    continue
   parts = PurePosixPath(n[len(ROOT):]).parts
   if len(parts) == 5:
    try:
     manifest = json.loads(z.read(info))
     title = manifest.get('displayName') or manifest.get('name')
     if isinstance(title, str) and title.strip() and len(title) <= 100 and title.isprintable():
      plugin_titles[parts[3]] = title.strip()
    except (ValueError, KeyError, TypeError):
     continue
  for n in names:
   if not n.startswith(ROOT): continue
   p = PurePosixPath(n[len(ROOT):])
   if len(p.parts) >= 4 and p.parts[:3] == ('.gemini', 'config', 'skills'):
    name = p.parts[3]
    if not name.startswith('.') and len(p.parts) >= 5:
     result.append({'id':'.gemini/config/skills/'+name,'label':'Skill: '+name,'provider':'antigravity','category':'skills'})
   if len(p.parts) >= 4 and p.parts[:3] == ('.gemini', 'config', 'plugins'):
    name = p.parts[3]
    if not name.startswith('.'):
     title = plugin_titles.get(name, name)
     result.append({'id':'.gemini/config/plugins/'+name,'label':'Plugin: '+title,'provider':'antigravity','category':'plugins'})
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
 elif PROVIDER == 'claude':
  for p, label in CLAUDE_FILES.items():
   if _has_entry(names, p): result.append({'id':p,'label':label,'provider':'claude','category':'files'})
  if _has_entry(names, CLAUDE_DESKTOP_SKILLS_PLUGIN):
   result.append({'id':CLAUDE_DESKTOP_SKILLS_PLUGIN,'label':'Desktop Skills-Plugin','provider':'claude','category':'skills'})
  for n in names:
   if not n.startswith(ROOT): continue
   p = PurePosixPath(n[len(ROOT):])
   if len(p.parts) >= 3 and p.parts[:2] == ('.claude', 'skills'):
    name = p.parts[2]
    if not name.startswith('.') and len(p.parts) >= 4:
     result.append({'id':'.claude/skills/'+name,'label':'Skill: '+name,'provider':'claude','category':'skills'})
   if len(p.parts) >= 3 and p.parts[:2] == ('.claude', 'plugins'):
    name = p.parts[2]
    if not name.startswith('.'):
     result.append({'id':'.claude/plugins/'+name,'label':'Plugin: '+name,'provider':'claude','category':'plugins'})
 seen=set();out=[]
 for item in result:
  if item['id'] not in seen:seen.add(item['id']);out.append(item)
 return sorted(out,key=lambda x:x['label'].casefold())
def restore(z, selection, allow_group=False):
 allowed={i['id'] for i in available(z)}
 if allow_group:
  if PROVIDER == 'codex':
   allowed.update({'.codex/skills','.codex/plugins'})
  elif PROVIDER == 'antigravity':
   allowed.update({'.gemini/config/skills','.gemini/config/plugins'})
  elif PROVIDER == 'claude':
   allowed.update({'.claude/skills','.claude/plugins',CLAUDE_DESKTOP_SKILLS_PLUGIN})
 if selection not in allowed:raise ValueError('Dieser Bestandteil ist im Backup nicht verfügbar.')
 if selection == MONITOR_APP:
  return install_monitor()
 archive_root=ROOT+selection; entries=[i for i in z.infolist() if i.filename.rstrip('/')==archive_root or i.filename.startswith(archive_root+'/')]
 if not entries:raise ValueError('Bestandteil fehlt im Archiv.')
 home=Path.home().resolve();dest=home.joinpath(*PurePosixPath(selection).parts);parent=dest.parent
 if not parent.resolve().is_relative_to(home):raise ValueError('Der Zielpfad liegt außerhalb des Benutzerordners.')
 parent.mkdir(parents=True,exist_ok=True)
 with tempfile.TemporaryDirectory(prefix='.codex-restore-',dir=parent) as tmp:
  stage=Path(tmp)/dest.name
  is_dir=any(i.filename.startswith(archive_root+'/') and i.filename.rstrip('/')!=archive_root for i in entries)
  if is_dir:stage.mkdir()
  seen=set()
  for info in entries:
   path=PurePosixPath(info.filename)
   if path.is_absolute() or '..' in path.parts or stat.S_ISLNK(info.external_attr>>16):raise ValueError('Unsicherer Archivinhalt; Wiederherstellung abgebrochen.')
   relative=info.filename[len(archive_root):].lstrip('/')
   if not relative:
    if not is_dir and not info.is_dir():
     with z.open(info) as src,stage.open('wb') as dst:shutil.copyfileobj(src,dst)
     mode=(info.external_attr>>16)&0o777
     if mode:os.chmod(stage,mode)
    continue
   if relative in seen:raise ValueError('Doppelter Archivpfad.')
   seen.add(relative);target=stage.joinpath(*PurePosixPath(relative).parts)
   if info.is_dir():target.mkdir(parents=True,exist_ok=True);continue
   target.parent.mkdir(parents=True,exist_ok=True)
   with z.open(info) as src,target.open('wb') as dst:shutil.copyfileobj(src,dst)
   mode=(info.external_attr>>16)&0o777
   if mode:os.chmod(target,mode)
  if not stage.exists():raise ValueError('Bestandteil konnte nicht gelesen werden.')
  previous=replace_item(stage,dest)
  return {'destination':str(dest),'previous':str(previous) if previous else None}
def restore_all(z, include_monitor=True):
 names=z.namelist()
 links=read_xcode_links(z)
 if PROVIDER == 'codex':
  selections=['.codex/skills','.codex/plugins']+list(FILES)
  for selection in selections:
   if not _has_entry(names, selection):
    raise ValueError('Das Backup ist unvollständig: '+selection)
  if include_monitor and ROOT+MONITOR_APP+'/Contents/Info.plist' in names:
   selections.append(MONITOR_APP)
 elif PROVIDER == 'antigravity':
  possible = list(ANTIGRAVITY_FILES) + ['.gemini/config/skills', '.gemini/config/plugins']
  selections = [s for s in possible if _has_entry(names, s)]
  if not selections:
   raise ValueError('Das Antigravity-Backup enthält keine wiederherstellbaren Bestandteile.')
 elif PROVIDER == 'claude':
  possible = list(CLAUDE_FILES) + ['.claude/skills', '.claude/plugins', CLAUDE_DESKTOP_SKILLS_PLUGIN]
  selections = [s for s in possible if _has_entry(names, s)]
  if not selections:
   raise ValueError('Das Claude-Backup enthält keine wiederherstellbaren Bestandteile.')
 else:
  raise ValueError('Unbekannter Sicherungstyp.')
 completed=[]
 try:
  for selection in selections:completed.append(restore(z,selection,allow_group=True))
  if links:
   restore_xcode_links(links, completed)
 except Exception as exc:
  errors=[]
  for result in reversed(completed):
   dest=Path(result['destination']);previous=result['previous']
   try:
    if os.path.lexists(dest):
     if dest.is_dir() and not dest.is_symlink():shutil.rmtree(dest)
     else:dest.unlink()
    if previous:os.rename(previous,dest)
   except OSError as rollback_error:errors.append(str(rollback_error))
  if errors:raise RuntimeError('Wiederherstellung fehlgeschlagen; Rücksetzen unvollständig: '+ '; '.join(errors)) from exc
  raise RuntimeError('Wiederherstellung fehlgeschlagen; bisherige Bestandteile wurden zurückgesetzt: '+str(exc)) from exc
 result={'count':len(completed),'previous':[r['previous'] for r in completed if r['previous']]}
 if MONITOR_APP in selections:
  result['monitorMessage']=register_monitor(completed[len(selections)-1]['destination'])
 return result
def main():
 global ROOT, PROVIDER
 if sys.argv[1:] == ['install-monitor']:
  result=install_monitor()
  result['monitorMessage']=register_monitor(result['destination'])
  print(json.dumps(result,ensure_ascii=False))
  return
 if len(sys.argv)<3:raise ValueError('Aufruf unvollständig.')
 with zipfile.ZipFile(sys.argv[2]) as z:
  names=z.namelist()
  PROVIDER, ROOT = _detect_archive(names)
  if sys.argv[1]=='list' and len(sys.argv)==3:
   result=available(z)
   if not result:raise ValueError('Keine wiederherstellbaren Bestandteile im Backup gefunden.')
  elif sys.argv[1]=='restore' and len(sys.argv)==4:
   result=restore(z,sys.argv[3])
   if sys.argv[3]==MONITOR_APP:
    result['monitorMessage']=register_monitor(result['destination'])
  elif sys.argv[1]=='restore-all' and sys.argv[3:] in ([], ['--without-monitor']):
   result=restore_all(z, include_monitor=len(sys.argv)==3)
  else:raise ValueError('Unbekannte Aktion.')
 print(json.dumps(result,ensure_ascii=False))
if __name__=='__main__':
 try:main()
 except Exception as exc: print(str(exc),file=sys.stderr);sys.exit(1)
