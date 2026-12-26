# Agent Restore

[English](README.md) · [Changelog auf Englisch](CHANGELOG.md) · [App aus dem Quellcode bauen](BUILD.md) · [Backup im Terminal starten](BUILD.md#run-a-backup-from-terminal)

Agent Restore (früher Codex Restore) sichert KI-Einstellungen und lokale Chats auf Macs mit Apple Silicon und kann sie wiederherstellen. Die App unterstützt auch vier MCP-Server.

Die technische Bundle-ID (`io.github.schrotty74.codexrestore`) bleibt unverändert, damit bestehende Einstellungen und Sicherungsziele erhalten bleiben.

[Agent Restore 1.3](https://github.com/Schrotty74/agent-restore/releases/tag/v1.3) unterstützt zusätzlich Antigravity und Claude. Die [vorherige Version 1.2](https://github.com/Schrotty74/agent-restore/releases/tag/v1.2) heißt noch Codex Restore und unterstützt Codex und MCPs.

## Funktionen

- **KI-Einstellungen sichern:** Sichere Einstellungen, Skills, Plugins und lokale MCP-Konfigurationen von Codex, Google Antigravity sowie Claude Desktop und Claude Code. Jeder Anbieter bekommt eine eigene ZIP-Datei.
- **Gezielt wiederherstellen mit Vorschau:** Die App erkennt den Anbieter des ZIP-Backups. Stell eine Datei, einen Skill, ein Plugin oder die gesamte Einrichtung wieder her. Vor dem Ersetzen zeigt eine dateigenaue Vorschau neue, geänderte, unveränderte, lokal neuere und nur lokale Dateien und prüft Archivpfade sowie Symlinks. Vorhandene Dateien werden vorab gesichert; **Aufräumen …** verschiebt ältere Sicherheitskopien im Hintergrund in den Papierkorb.
- **Sicherung prüfen & Benachrichtigungen:** **Sicherung prüfen** spielt die neuesten KI-Sicherungen testweise in einen isolierten temporären Ordner zurück und meldet, ob alles vollständig ist. macOS-Mitteilungen informieren über Abschluss oder Abbruch von Backups und Prüfungen.
- **Lokale Chats sichern:** Sichere einen einzelnen Chat, mehrere markierte Chats oder per Sammelsicherung alle passenden Chats aus Codex, Google Antigravity oder Claude Code. Alle drei Anbieter trennen aktive und archivierte Chats; eine lesbare Markdown-Kopie ist optional.
- **Einzelne Chats wiederherstellen:** Ein vorhandener Chat mit derselben ID wird nicht überschrieben. Cloud-Chats aus Claude.ai sind nicht enthalten.
- **Sicherungsziele:** Wähle einen lokalen Ordner und bei Bedarf ein zweites Ziel. Die App vergleicht neue Kopien per SHA-256, bevor sie ältere Sicherungen ablöst.
- **MCP-Wiederherstellung & Codex Monitor:** Sichere Apple Mail, PhotoCraft, WordCraft und Pixelmator Pro oder starte die zugehörigen Wiederherstellungswerkzeuge, wenn die MCP-Sicherung eingerichtet ist. Den gebündelten **Codex Monitor** installierst du über seinen eigenen Reiter.

## Installation

Lade die DMG unter [Releases](https://github.com/Schrotty74/agent-restore/releases) herunter, öffne sie und ziehe **Agent Restore** auf die Verknüpfung **Applications**. Das ZIP enthält dieselbe App. Die App läuft auf Macs mit Apple Silicon und macOS 14 oder neuer. Die Sicherungs- und Wiederherstellungsskripte benötigen Python 3.10 oder neuer. Da die App ad hoc signiert und nicht notarisiert ist, kann macOS beim ersten Start eine Freigabe unter **Systemeinstellungen → Datenschutz & Sicherheit** verlangen.

## Sicherung erstellen

Öffne für die Sicherung deiner Einrichtung den Reiter **KI & MCPs**.

1. Wähle unter **Lokale Sicherung** deinen Sicherungsordner. Wenn die MCP-Server mitgesichert werden sollen, muss der Ordner `MCP-Wiederherstellung` enthalten. Für eine Kopie wählst du unter **Zweite Sicherung** einen weiteren Ordner, etwa in iCloud Drive. Mit dem × daneben wechselst du zurück zur rein lokalen Sicherung.
2. Wähle über die Checkboxen **Codex**, **Antigravity**, **Claude** und **MCPs** aus, was gesichert werden soll.
3. Klicke auf **Backup starten**. Wenn **MCPs** aktiv ist, gib das Passwort des verschlüsselten Mail-Images ein und bestätige die nötigen Schlüsselbundabfragen. Bei reinen KI-Sicherungen ohne MCPs entfällt die Passwortabfrage.
4. Den Fortschritt und das Ergebnis siehst du im Hauptfenster. Bei zwei Zielen vergleicht das Skript alle neuen Dateien per SHA-256, bevor es ältere Sicherungen ablöst. Pro Ziel bleiben die zwei neuesten ZIPs je Anbieter und eine vorherige Generation jeder MCP-Sicherung erhalten.

| Sicherung | Archiv / Inhalt |
| --- | --- |
| Codex | `codex sicherung <Datum>.zip`: Skills, Plugins, Einstellungen, Anweisungen, Hooks und die Skill-Sperrdatei. Unverschlüsselt; kann vertrauliche Einstellungen enthalten. |
| Google Antigravity | `antigravity sicherung <Datum>.zip`: `.gemini/GEMINI.md`, `config.json`, `mcp_config.json`, vorhandene Hooks/Regeln/Projekte/Sidecars, Skills und Plugins. Cookies, Tokens und Caches (`~/Library/Application Support/Antigravity/`, `~/.gemini/antigravity/cache/`, `node_modules`) werden ausgeschlossen. Unverschlüsselt. |
| Claude | `claude sicherung <Datum>.zip`: `claude_desktop_config.json`, `plugin-list`, das Desktop-Skills-Plugin, vorhandene `.claude`-Einstellungen, Skills, Agents, Commands, Plugins, Hooks, Projekt-Memory und Texte geplanter Aufgaben sowie bereinigte MCP-Server-Einträge. Cookies, Local Storage und Caches werden ausgeschlossen. Unverschlüsselt. |
| [Apple Mail MCP](https://github.com/Schrotty74/apple-mail-mcp) | Server, Mail-MCP-Konfiguration und zugehörige Zugangsdaten in einem passwortgeschützten Image. |
| PhotoCraft und WordCraft | Der jeweilige Server und die zugehörige App. |
| Pixelmator Pro MCP | Der MCP-Server. Pixelmator Pro wird gesondert installiert. |

Die MCP-Server liegen gemeinsam unter `MCP-Wiederherstellung`; die anbieterspezifische MCP-Konfiguration steckt jeweils im eigenen KI-ZIP.

Für Antigravity- und Claude-Sicherungen ohne MCPs reicht ein leerer Sicherungsordner. Für Codex- und MCP-Sicherungen aktualisiert der Lauf eine bestehende Einrichtung: Bei aktivem MCP-Backup braucht jedes gewählte Ziel die vier MCP-Wiederherstellungsordner mit ihren Startern und aktuellen Archiven; das erste Ziel braucht zusätzlich ein kompatibles verschlüsseltes Mail-Image und (bei aktivem Codex-Backup) ein vorhandenes Codex-ZIP. Wie du dieses erste Sicherungs-Layout ohne alte Archive anlegst, steht in den [Einrichtungshinweisen](BUILD.md#first-time-backup-layout-without-existing-archives) und in der [Anleitung für den MCP-Server-Ordner](MCP-Wiederherstellung/MCP-Server-Ort.md).

## Wiederherstellen

- Unter **KI-Wiederherstellung** wählst du ein vorhandenes ZIP von Codex, Google Antigravity oder Claude. Die App erkennt den Anbieter automatisch. Du kannst einzelne Dateien, Skills oder Plugins oder alle enthaltenen Bestandteile wiederherstellen. Vor dem Ersetzen zeigt die Bestätigung, wie viele Dateien neu, geändert, unverändert, auf dem Mac neuer oder nur lokal vorhanden sind, und lehnt unsichere Pfade sowie Symlinks ab. Bei Antigravity werden auch Skills aus Plugins (etwa `Migrated Codex Settings`, `Firebase`, `Google Calendar`) einzeln im Reiter **Skills** angezeigt. Vorhandene Dateien oder Ordner werden vor dem Ersetzen gesichert; **Aufräumen …** verschiebt ältere Sicherheitskopien nach Rückfrage im Hintergrund in den Papierkorb.
- **Sicherung prüfen** testet die neuesten KI-ZIPs durch eine Wiederherstellung in einen isolierten temporären Ordner und meldet, ob alle Bestandteile vollständig sind.
- Sicherungen für Codex, Antigravity und Claude erfassen vorhandene Xcode-Verknüpfungen zum englischen und deutschen Humanizer. **Alles wiederherstellen** legt diese Verknüpfungen neu an, wenn die zugehörigen Skills wiederhergestellt werden.
- Unter **MCP-Wiederherstellung** öffnet die App das gewählte Skript im Terminal. Sie sucht zuerst im ersten und dann im zweiten Sicherungsordner. Starter, Hilfsdateien und Archiv gehören in denselben Ordner. Die [MCP-Anleitungen](MCP-Wiederherstellung/MCP-Server-Ort.md) nennen die Voraussetzungen, etwa Node.js, Xcode Command Line Tools, Anmeldung in Apple Mail und macOS-Berechtigungen.
- Mit **MCP-Server-Ort ändern …** wählst du über den installierten Starthelfer einen anderen gemeinsamen Server-Ordner aus. Starte die genutzten KI-Apps anschließend neu.
- **Codex Monitor** lässt sich direkt über den eigenen Reiter installieren und wird in Codex-Sicherungen mitgesichert, wenn die App im Benutzer-Programme-Ordner liegt.

Auf einem neuen Mac überträgst du deine Sicherungsordner separat und wählst ihre neuen Orte in der App aus. Ein vorhandenes KI-ZIP kannst du auch ohne eingerichtete Sicherungsziele öffnen. Das Release enthält nur die App und ihre Skripte; Archive, Zugangsdaten und lokale Einstellungen bleiben bei dir.

## Lokale Chats sichern und wiederherstellen

Unter **Chats → Chats sichern …** wählst du oben den Anbieter (**Codex**, **Antigravity** oder **Claude**) und sicherst einen einzelnen Chat, mehrere markierte Chats oder per **Sammelsicherung** alle passenden Chats auf einmal. Mit **Markdown-Lesekopie mitsichern** legst du zusätzlich eine lesbare Datei ab.

- **Codex:** Sichert die Original-Sitzungsdatei (`.jsonl` oder `.jsonl.zst`). Aktive und archivierte Chats lassen sich getrennt in Sammelsicherungen packen.
- **Google Antigravity:** Sichert `conversation.db` konsistent per SQLite-Backup (inklusive WAL-Daten und Integritätsprüfung) sowie vorhandene `annotations.pbtxt`, `brain/` (Screenshots, Artefakte, Logs) und ein Manifest. Aktive und archivierte Chats lassen sich getrennt sichern. `conversation_summaries.db` wird nicht verändert; Antigravity baut den Seiteneintrag nach einem Neustart selbst wieder auf.
- **Claude:** Sichert lokale Claude-Code-Sitzungen (`.jsonl`) samt zugehörigem Sidecar-Ordner, Claude-Desktop-Metadaten (`local_*.json`) und optionalen `scratch-workspaces`. Aktive und archivierte Chats lassen sich getrennt sichern. Klassische Claude.ai-Chats liegen in der Cloud und werden hier nicht erfasst.

Wähle unter **Chat wiederherstellen …** den Sicherungsordner eines einzelnen Chats oder seine Sitzungsdatei. Agent Restore erkennt Codex, Antigravity und Claude automatisch und erhält vorhandene Chats mit derselben ID. Ein wiederhergestellter Codex-Chat lässt sich direkt in Codex öffnen; bei Antigravity genügt ein Neustart der App, damit der Chat wieder in der Seitenleiste erscheint.

## Aktueller Teststand

- **Codex:** Sicherung, Wiederherstellung und Einzel-Chat-Wiederherstellung wurden getestet.
- **Google Antigravity:** Konfigurationssicherung (inkl. SHA-256-Abgleich und Plugin-Skills) sowie Sicherung, Löschen und Wiederherstellen eines Test-Chats (sichtbar nach Neustart) wurden getestet.
- **Claude:** Konfigurationssicherung sowie lokale Chat-Sicherung und -Wiederherstellung wurden live und zusätzlich per automatisierten Tests in einer isolierten Umgebung getestet.
- **Neuer Mac:** Eine vollständige Wiederherstellung auf einem frisch eingerichteten Mac steht noch aus.

Im Menü **Darstellung** stehen System, Glass, Elfenbein und Herbst zur Auswahl. Liquid-Glass-Steuerelemente setzen macOS 26 oder neuer voraus. Ab macOS 27 reagieren die nativen Glasbuttons auf Mausbewegungen.

## Lizenz

[GNU GPL v3.0](LICENSE)
