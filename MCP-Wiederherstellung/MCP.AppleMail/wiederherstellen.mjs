import { spawnSync } from 'node:child_process';
import { chmodSync, cpSync, existsSync, mkdirSync, readFileSync, readdirSync, writeFileSync, copyFileSync } from 'node:fs';
import { homedir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { createHash } from 'node:crypto';

const here = dirname(fileURLToPath(import.meta.url));
const home = homedir();
let root;
const config = join(home, '.config', 'macos-mcp');
const codexDir = process.env.CODEX_HOME || join(home, '.codex');
const configToml = join(codexDir, 'config.toml');
let device;
function run(cmd, args, options = {}) {
 const r = spawnSync(cmd, args, { encoding: 'utf8', ...options });
 if (r.error || r.status !== 0) throw new Error(`${cmd.split('/').pop()} fehlgeschlagen`);
 return r.stdout ?? '';
}
try {
 if (process.platform !== 'darwin' || Number(process.versions.node.split('.')[0]) < 20) throw new Error('macOS und Node.js ab Version 20 sind erforderlich.');
 run('/bin/bash', [join(here, 'mcp-server-start'), 'install']);
 root = join(run('/bin/bash', [join(here, 'mcp-server-start'), 'root']).trim(), 'macos-mcp');
 run('/usr/bin/xcrun', ['--find', 'swiftc']);
 const codexCandidates = ['codex', '/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex'];
 const codex = codexCandidates.find(c => spawnSync(c, ['--version'], {stdio:'ignore'}).status === 0);
 if (!codex) console.log('Codex wurde nicht gefunden. Der Mail-MCP wird trotzdem wiederhergestellt; die Codex-Registrierung wird übersprungen.');
 const images = readdirSync(here).filter(n => /^MCP Plugin Backup Finder .*\.sparseimage$/.test(n)).sort();
 if (!images.length) throw new Error('Das korrigierte MCP-Backup muss im selben Ordner wie der Installer liegen.');
 const image = join(here, images.at(-1));
 console.log('Backup wird geöffnet. Bitte das Backup-Passwort im macOS-Fenster eingeben.');
 const password = run('/usr/bin/osascript', ['-e', 'text returned of (display dialog "Passwort für das verschlüsselte MCP-Mail-Backup:" default answer "" with hidden answer buttons {"Abbrechen", "Öffnen"} default button "Öffnen")']).replace(/\r?\n$/, '');
 const plist = run('/usr/bin/hdiutil', ['attach','-stdinpass','-plist','-nobrowse','-readonly',image], {input:Buffer.concat([Buffer.from(password, 'utf8'),Buffer.from([0])]),maxBuffer:8*1024*1024});
 const json = run('/usr/bin/plutil', ['-convert','json','-o','-','-'], {input:plist});
 const entry = JSON.parse(json)['system-entities'].find(x => x['mount-point']);
 if (!entry) throw new Error('Backup konnte nicht eingebunden werden.');
 device = entry['dev-entry'];
 const mounted = entry['mount-point'];
 const source = join(mounted,'source');
 const privateDir = join(mounted,'local-private');
 const mailPath = join(privateDir,'mail.json');
 const credentials = join(privateDir,'mcp-keychain-credentials.json');
 if (![join(source,'package.json'),join(source,'scripts','build.mjs'),mailPath,credentials].every(existsSync)) throw new Error('Backup ist unvollständig.');
 console.log('Prüfe die Sicherung.');
 for (const line of readFileSync(join(mounted,'MANIFEST.sha256'),'utf8').split('\n').filter(Boolean)) {
  const match = line.match(/^([a-f0-9]{64})  ([^\n]+)$/);
  if (!match) throw new Error('Backup-Prüfliste ungültig.');
  if (match[2] === '.DS_Store' || match[2].startsWith('.fseventsd/')) continue;
  const path = resolve(mounted,match[2]);
  if (!path.startsWith(resolve(mounted) + '/')) throw new Error('Backup-Prüfpfad ungültig.');
  if (createHash('sha256').update(readFileSync(path)).digest('hex') !== match[1]) throw new Error('Backup-Integrität fehlgeschlagen.');
 }
 const accounts = JSON.parse(readFileSync(mailPath,'utf8')).accounts;
 const entries = JSON.parse(readFileSync(credentials,'utf8'));
 const refs = new Set(accounts.flatMap(a => [a.imap.auth,a.smtp.auth].map(x => JSON.stringify([x.keychainService,x.keychainAccount]))));
 if (!Array.isArray(entries) || entries.some(e => !refs.has(JSON.stringify([e.service,e.account])) || typeof e.password !== 'string') || [...refs].some(ref => !entries.some(e => JSON.stringify([e.service,e.account]) === ref))) throw new Error('Zugangsdaten stimmen nicht mit der Mailkonfiguration überein.');
 console.log('Installiere oder verwende die vorhandene MCP-Installation.');
 if (!existsSync(root)) {
  mkdirSync(dirname(root),{recursive:true}); cpSync(source,root,{recursive:true,errorOnExist:true,force:false});
  run('npx',['--yes','pnpm@10.20.0','install','--frozen-lockfile','--ignore-scripts'],{cwd:root,stdio:'inherit'});
  run(process.execPath,[join(root,'scripts','build.mjs')],{cwd:root,stdio:'inherit'});
 } else if (!existsSync(join(root,'dist','index.js')) || !existsSync(join(root,'bin','run.cjs'))) throw new Error('Am Installationsort liegt bereits ein unvollständiger oder anderer MCP. Nichts wurde überschrieben.');
 mkdirSync(config,{recursive:true,mode:0o700});
 const destMail = join(config,'mail.json');
 if (!existsSync(destMail)) { copyFileSync(mailPath,destMail,1); chmodSync(destMail,0o600); } else { console.log('Vorhandene Mailkonfiguration bleibt erhalten.'); }
 if (existsSync(destMail)) {
  const actual = JSON.parse(readFileSync(destMail,'utf8')).accounts;
  const allowed = new Set(actual.flatMap(a => [a.imap.auth,a.smtp.auth].map(x => JSON.stringify([x.keychainService,x.keychainAccount]))));
  const matching = entries.filter(e => allowed.has(JSON.stringify([e.service,e.account])));
  run('/usr/bin/swift',[join(here,'keychain.swift')],{input:JSON.stringify(matching),maxBuffer:1024*1024});
  console.log('Vorhandene Schlüsselbund-Einträge bleiben erhalten; passende fehlende Einträge wurden ergänzt.');
 }
 const gmailFile=join(config,'gmail.json');
 const savedGmail=join(privateDir,'gmail.json');
 if (!existsSync(gmailFile) && existsSync(savedGmail)) { copyFileSync(savedGmail,gmailFile,1); chmodSync(gmailFile,0o600); }
 if (!existsSync(gmailFile) && existsSync(join(root,'scripts','configure-gmail.mjs'))) {
  const r=spawnSync(process.execPath,[join(root,'scripts','configure-gmail.mjs')],{cwd:root,env:{...process.env,MACOS_MCP_GMAIL_CONFIG:gmailFile},stdio:'inherit'});
  if (r.status!==0) console.log('Gmail-Zuordnung noch offen: Apple Mail anmelden und Anleitung beachten.');
 }
 if (!codex) {
  console.log('Hinweis: Codex ist nicht installiert. Der Mail-MCP kann bei Bedarf für Codex, Antigravity oder Claude registriert werden.');
 } else {
  mkdirSync(codexDir,{recursive:true,mode:0o700});
  const existing=existsSync(configToml)?readFileSync(configToml,'utf8'):'';
  const alreadyRegistered = spawnSync(codex,['mcp','get','macos-mcp'],{stdio:'ignore'}).status === 0;
  if (alreadyRegistered || /^\s*\[mcp_servers\.(?:macos-mcp|"macos-mcp"|'macos-mcp')(?:\.|\])/m.test(existing)) console.log('Bestehende macos-mcp-Registrierung bleibt erhalten.');
  else {
   run(codex,['mcp','list'],{stdio:'ignore'});
   const quote=JSON.stringify;
   const fragment=`\n[mcp_servers.macos-mcp]\ncommand = ${quote('/bin/bash')}\nargs = [${quote('-c')}, ${quote('exec "$HOME/.local/bin/mcp-server-start" run macos-mcp')}]\nenabled = true\nstartup_timeout_sec = 60\ntool_timeout_sec = 90\nenabled_tools = ["mail_messages", "contacts_people", "calendar_events", "calendar_calendars", "notes_items", "notes_folders", "messages_chat"]\n\n[mcp_servers.macos-mcp.env]\nMACOS_MCP_MAIL_CONFIG = ${quote(destMail)}\nMACOS_MCP_GMAIL_CONFIG = ${quote(gmailFile)}\n`;
   if (existing) { const backup=configToml+'.vor-mcp-wiederherstellung-'+Date.now();writeFileSync(backup,existing,{mode:0o600,flag:'wx'}); }
   writeFileSync(configToml,existing+fragment,{mode:0o600});
   try { run(codex,['mcp','list'],{stdio:'ignore'}); } catch(e) { writeFileSync(configToml,existing,{mode:0o600}); throw e; }
   console.log('MCP in Codex registriert.');
  }
 }
 console.log('\nFertig. KI-App bei Bedarf neu starten; Gmail in Apple Mail anmelden und macOS-Zugriffe erlauben. Danach Konten lesend prüfen.');
} catch(e) { console.error('\nWiederherstellung angehalten:',e.message); console.error('Vorhandene Maildateien und Schlüsselbund-Einträge wurden nicht überschrieben. Fehlende Schritte stehen in source/RESTORE.md im Backup.'); process.exitCode=1; }
finally { if(device) spawnSync('/usr/bin/hdiutil',['detach',device,'-quiet'],{stdio:'ignore'}); }
