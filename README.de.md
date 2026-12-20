# Agent Restore

[English](README.md) · [Changelog auf Englisch](CHANGELOG.md) · [App aus dem Quellcode bauen](BUILD.md) · [Backup im Terminal starten](BUILD.md#run-a-backup-from-terminal)

Agent Restore (früher Codex Restore) ist eine macOS-App zum Sichern und Wiederherstellen lokaler Einrichtungen für **Codex**, **Google Antigravity** und **Claude (Desktop & Claude Code)** sowie für vier gemeinsame MCP-Server. Die App sichert in einen lokalen Ordner deiner Wahl, legt auf Wunsch eine zweite Kopie an, stellt Konfigurations-ZIPs gezielt oder vollständig wieder her und öffnet die Wiederherstellungsskripte der MCP-Server.

Die technische Bundle-ID (`io.github.schrotty74.codexrestore`) bleibt unverändert, damit bestehende Einstellungen und Sicherungsziele erhalten bleiben.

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
| Claude | `claude sicherung <Datum>.zip`: `claude_desktop_config.json`, `config.json`, `plugin-list`, das Desktop-Skills-Plugin sowie vorhandene `.claude`-Einstellungen, Skills, Agents, Commands, Plugins und Hooks. Cookies, Local Storage und Caches werden ausgeschlossen. Unverschlüsselt. |
| [Apple Mail MCP](https://github.com/Schrotty74/apple-mail-mcp) | Server, Mail-MCP-Konfiguration und zugehörige Zugangsdaten in einem passwortgeschützten Image. |
| PhotoCraft und WordCraft | Der jeweilige Server und die zugehörige App. |
| Pixelmator Pro MCP | Der MCP-Server. Pixelmator Pro wird gesondert installiert. |

Die MCP-Server liegen gemeinsam unter `MCP-Wiederherstellung`; die anbieterspezifische MCP-Konfiguration steckt jeweils im eigenen KI-ZIP.

Für den MCP-Teil aktualisiert der Sicherungslauf eine bestehende Einrichtung. Jedes gewählte Ziel braucht die vier MCP-Wiederherstellungsordner mit ihren Startern und aktuellen Archiven, das erste Ziel zusätzlich ein kompatibles verschlüsseltes Mail-Image und (bei aktivem Codex-Backup) ein vorhandenes Codex-ZIP. Details stehen in den [Bau- und Einrichtungshinweisen](BUILD.md) und der [Anleitung für den MCP-Server-Ordner](MCP-Wiederherstellung/MCP-Server-Ort.md).

## Wiederherstellen

- Unter **KI-Wiederherstellung** wählst du ein vorhandenes ZIP von Codex, Google Antigravity oder Claude. Die App erkennt den Anbieter automatisch. Du kannst einzelne Dateien, Skills oder Plugins oder alle enthaltenen Bestandteile wiederherstellen. Bei Antigravity werden auch Skills aus Plugins (etwa `Migrated Codex Settings`, `Firebase`, `Google Calendar`) einzeln im Reiter **Skills** angezeigt. Vorhandene Dateien oder Ordner werden vor dem Ersetzen gesichert.
- Neue Codex-Sicherungen merken sich, ob der englische und der deutsche Humanizer mit Xcode verknüpft sind. **Alles wiederherstellen** legt diese Verknüpfungen auf dem aktuellen Mac neu an.
- Wenn Codex Monitor im Programmeordner deines Benutzerordners installiert ist, sichert das Codex-ZIP auch die Hintergrund-App. Im Reiter **Codex Monitor** (bei Codex-ZIPs oder ohne geöffnetes Archiv) kannst du die mitgelieferte App auch ohne ZIP installieren und bei macOS anmelden. Falls macOS eine Freigabe verlangt, aktiviere **Codex Monitor** unter **Systemeinstellungen → Allgemein → Anmeldeobjekte & Erweiterungen → Hintergrundaktivität von Apps**.
- Unter **MCP-Wiederherstellung** öffnet die App das gewählte Skript im Terminal. Sie sucht zuerst im ersten und dann im zweiten Sicherungsordner. Starter, Hilfsdateien und Archiv gehören in denselben Ordner. Die [MCP-Anleitungen](MCP-Wiederherstellung/MCP-Server-Ort.md) nennen die Voraussetzungen, etwa Node.js, Xcode Command Line Tools, Anmeldung in Apple Mail und macOS-Berechtigungen.
- Mit **MCP-Server-Ort ändern …** wählst du über den installierten Starthelfer einen anderen gemeinsamen Server-Ordner aus. Starte die genutzten KI-Apps anschließend neu.

Auf einem neuen Mac überträgst du deine Sicherungsordner separat und wählst ihre neuen Orte in der App aus. Ein vorhandenes KI-ZIP kannst du auch ohne eingerichtete Sicherungsziele öffnen. Das Release enthält nur die App und ihre Skripte; Archive, Zugangsdaten und lokale Einstellungen bleiben bei dir.

## Lokale Chats sichern und wiederherstellen

Unter **Chats → Chats sichern …** wählst du oben den Anbieter (**Codex**, **Antigravity** oder **Claude**) und sicherst einen einzelnen Chat oder per **Sammelsicherung** alle passenden Chats auf einmal. Mit **Markdown-Lesekopie mitsichern** legst du zusätzlich eine lesbare Datei ab.

- **Codex:** Sichert die Original-Sitzungsdatei (`.jsonl` oder `.jsonl.zst`). Aktive und archivierte Chats lassen sich getrennt in Sammelsicherungen packen.
- **Google Antigravity:** Sichert `conversation.db` konsistent per SQLite-Backup (inklusive WAL-Daten und Integritätsprüfung) sowie vorhandene `annotations.pbtxt`, `brain/` (Screenshots, Artefakte, Logs) und ein Manifest. `conversation_summaries.db` wird nicht verändert; Antigravity baut den Seiteneintrag nach einem Neustart selbst wieder auf.
- **Claude:** Sichert lokale Claude-Code-Sitzungen (`.jsonl`). Klassische Claude.ai-Chats liegen in der Cloud und werden hier nicht erfasst.

Wähle unter **Chat wiederherstellen …** den Sicherungsordner eines einzelnen Chats oder seine Sitzungsdatei. Agent Restore erkennt Codex, Antigravity und Claude automatisch und erhält vorhandene Chats mit derselben ID. Ein wiederhergestellter Codex-Chat lässt sich direkt in Codex öffnen; bei Antigravity genügt ein Neustart der App, damit der Chat wieder in der Seitenleiste erscheint.

## Aktueller Teststand

- **Codex:** Sicherung, Wiederherstellung und Einzel-Chat-Wiederherstellung wurden getestet.
- **Google Antigravity:** Konfigurationssicherung (inkl. SHA-256-Abgleich und Plugin-Skills) sowie Sicherung, Löschen und Wiederherstellen eines Test-Chats (sichtbar nach Neustart) wurden getestet.
- **Claude:** Durch automatisierte Tests in einer isolierten Umgebung abgedeckt, mangels Abo noch nicht live getestet.
- **Neuer Mac:** Eine vollständige Wiederherstellung auf einem frisch eingerichteten Mac steht noch aus.

Im Menü **Darstellung** stehen System, Glass, Elfenbein und Herbst zur Auswahl. Liquid-Glass-Steuerelemente setzen macOS 26 oder neuer voraus. Ab macOS 27 reagieren die nativen Glasbuttons auf Mausbewegungen.

## Lizenz

[GNU GPL v3.0](LICENSE)
