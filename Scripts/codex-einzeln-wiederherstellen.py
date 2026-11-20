#!/usr/bin/env python3
"""List and selectively restore items from a Codex configuration ZIP."""
import datetime, json, os, shutil, stat, subprocess, sys, tempfile, zipfile
from pathlib import Path, PurePosixPath
ROOT = 'codex sicherung/'
FILES = {'.codex/AGENTS.md': 'AGENTS.md', '.codex/config.toml': 'config.toml', '.codex/hooks.json': 'hooks.json', '.agents/.skill-lock.json': 'Skill-Sperrdatei'}
LEGACY_MONITOR_PLIST = 'Library/LaunchAgents/com.kevinke.codex-monitor.plist'
MONITOR_APP = 'Applications/Codex Monitor.app'
XCODE_SKILLS = 'Library/Developer/Xcode/CodingAssistant/codex/skills'
XCODE_LINKS_FILE = 'xcode-skill-links.json'


def read_xcode_links(z):
    try:
        item = z.getinfo(ROOT + XCODE_LINKS_FILE)
    except KeyError:
        return []
    if item.file_size > 256 or stat.S_ISLNK(item.external_attr >> 16):
        raise ValueError('Die Liste der Xcode-Verknüpfungen ist ungültig.')
    links = json.loads(z.read(item))
    if (not isinstance(links, list) or len(links) > 2
            or any(name not in ('humanizer', 'humanizer-de') for name in links)
            or len(links) != len(set(links))):
        raise ValueError('Die Liste der Xcode-Verknüpfungen ist ungültig.')
    return links


def restore_xcode_links(links, completed):
    if not links:
        return
    home = Path.home().resolve()
    directory = home / XCODE_SKILLS
    if not directory.resolve().is_relative_to(home):
        raise ValueError('Der Xcode-Skill-Ordner liegt außerhalb des Benutzerordners.')
    directory.mkdir(parents=True, exist_ok=True)
    for name in links:
        target = home / '.codex/skills' / name
        if not (target / 'SKILL.md').is_file():
            raise ValueError(f'Der Xcode-Verknüpfung fehlt der wiederhergestellte Skill {name}.')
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
        raise ValueError('Diese Ausgabe von Codex Restore enthält keine Codex-Monitor-App.')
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


def available(z):
 names = z.namelist(); result = []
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
  if ROOT+p in names: result.append({'id':p,'label':label})
 if ROOT+LEGACY_MONITOR_PLIST in names:
  result.append({'id':LEGACY_MONITOR_PLIST,'label':'Codex Monitor – alte Startkonfiguration'})
 if ROOT+MONITOR_APP+'/Contents/Info.plist' in names:
  result.append({'id':MONITOR_APP,'label':'Codex Monitor – Hintergrund-App'})
 for n in names:
  if not n.startswith(ROOT):continue
  p=PurePosixPath(n[len(ROOT):])
  if len(p.parts)>=3 and p.parts[:2]==('.codex','skills'):
   name=p.parts[2]
   if not name.startswith('.') and len(p.parts)>=4: result.append({'id':'.codex/skills/'+name,'label':'Skill: '+name})
  if len(p.parts)>=6 and p.parts[:3]==('.codex','plugins','cache'):
   source, name = p.parts[3:5]
   if not source.startswith('.') and not name.startswith('.'):
    titles=display_names.get((source,name),set())
    title=next(iter(titles)) if len(titles)==1 else ('Unbekanntes Plugin: '+name if name.startswith('app-') else name)
    result.append({'id':'.codex/plugins/cache/'+source+'/'+name,'label':'Plugin: '+title})
 seen=set();out=[]
 for item in result:
  if item['id'] not in seen:seen.add(item['id']);out.append(item)
 return sorted(out,key=lambda x:x['label'].casefold())
def restore(z, selection, allow_group=False):
 allowed={i['id'] for i in available(z)}
 if allow_group:allowed.update({'.codex/skills','.codex/plugins'})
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
 links=read_xcode_links(z)
 selections=['.codex/skills','.codex/plugins']+list(FILES)
 names=z.namelist()
 for selection in selections:
  if not any(n.rstrip('/')==ROOT+selection or n.startswith(ROOT+selection+'/') for n in names):
   raise ValueError('Das Backup ist unvollständig: '+selection)
 if include_monitor and ROOT+MONITOR_APP+'/Contents/Info.plist' in names:
  selections.append(MONITOR_APP)
 completed=[]
 try:
  for selection in selections:completed.append(restore(z,selection,allow_group=True))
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
 global ROOT
 if sys.argv[1:] == ['install-monitor']:
  result=install_monitor()
  result['monitorMessage']=register_monitor(result['destination'])
  print(json.dumps(result,ensure_ascii=False))
  return
 if len(sys.argv)<3:raise ValueError('Aufruf unvollständig.')
 with zipfile.ZipFile(sys.argv[2]) as z:
  names=z.namelist()
  candidates=[prefix for prefix in ('codex sicherung/','') if any(n.startswith(prefix+'.codex/') for n in names)]
  if len(candidates)!=1:raise ValueError('Das ZIP enthält keine eindeutig erkennbare Codex-Sicherung.')
  ROOT=candidates[0]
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
