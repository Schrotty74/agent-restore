# Codex Restore

[English](README.md) · [Changelog auf Englisch](CHANGELOG.md) · [App aus dem Quellcode bauen](BUILD.md) · [Backup im Terminal starten](BUILD.md#run-a-backup-from-terminal)

Codex Restore ist eine macOS-App zum Sichern und Wiederherstellen einer vorhandenen Codex- und MCP-Einrichtung. Sie sichert in einen lokalen Ordner deiner Wahl und legt auf Wunsch eine zweite Kopie an, stellt Codex-Dateien aus einem ZIP wieder her und öffnet die Wiederherstellungsskripte für vier MCP-Server.

## Installation

Lade die DMG unter [Releases](https://github.com/Schrotty74/codex-restore/releases) herunter, öffne sie und ziehe **Codex Restore** auf die Verknüpfung **Applications**. Das ZIP enthält dieselbe App. Version 1.2 läuft auf Macs mit Apple Silicon und macOS 14 oder neuer. Codex- und MCP-Sicherungen sowie die Wiederherstellung aus einem Codex-ZIP benötigen Python 3.10 oder neuer. Die App ist ad hoc signiert. Da sie nicht notarisiert ist, kann macOS beim ersten Start eine Freigabe unter **Systemeinstellungen → Datenschutz & Sicherheit** verlangen.

## Sicherung erstellen

Öffne für die Sicherung deiner Einrichtung den Reiter **Codex & MCPs**.

1. Wähle unter **Lokale Sicherung** den vorhandenen Ordner, der `MCP-Wiederherstellung` enthält. Wenn du eine Kopie möchtest, wähle unter **Zweite Sicherung** einen anderen vorbereiteten Ordner, etwa in iCloud Drive. Mit dem × neben diesem Ordner wechselst du zurück zur rein lokalen Sicherung.
2. Klicke auf **Backup starten**, gib das Passwort des verschlüsselten Mail-Images ein und bestätige die nötigen Schlüsselbundabfragen.
3. Den Fortschritt und das Ergebnis siehst du im Hauptfenster. Bei zwei gewählten Ordnern vergleicht das Skript die neuen Kopien per SHA-256, bevor es ältere Sicherungen ablöst. Pro Ziel bleiben die zwei neuesten erkannten Codex-ZIPs und eine vorherige Generation jeder MCP-Sicherung erhalten.

Der Sicherungslauf aktualisiert eine bestehende Einrichtung. Jedes gewählte Ziel braucht die vier MCP-Wiederherstellungsordner mit ihren Startern und aktuellen Archiven. Das erste Ziel benötigt außerdem ein vorhandenes Codex-ZIP und ein kompatibles verschlüsseltes Mail-Image. Die Skripte verwenden den eingerichteten MCP-Server-Ordner und die üblichen Codex- und Mail-MCP-Konfigurationsordner in deinem Benutzerordner. Für die Sicherung müssen die Codex-Konfigurationsdateien und die Apps PhotoCraft und WordCraft vorhanden sein. Details stehen in den [Bau- und Einrichtungshinweisen](BUILD.md) und der [Anleitung für den MCP-Server-Ordner](MCP-Wiederherstellung/MCP-Server-Ort.md).

| Sicherung | Inhalt |
| --- | --- |
| Codex | Skills, Plugins, Einstellungen, Anweisungen, Hooks und die Skill-Sperrdatei. Das ZIP ist unverschlüsselt und kann vertrauliche Einstellungen enthalten. |
| [Apple Mail MCP](https://github.com/Schrotty74/apple-mail-mcp) | Server, Mail-MCP-Konfiguration und die dazugehörigen Zugangsdaten in einem passwortgeschützten Image. |
| PhotoCraft und WordCraft | Der jeweilige Server und die zugehörige App. |
| Pixelmator Pro MCP | Der MCP-Server. Pixelmator Pro wird gesondert installiert. |

## Wiederherstellen

Neue Sicherungen merken sich, ob der englische und der deutsche Humanizer mit Xcode verknüpft sind. **Alles wiederherstellen** legt die gesicherten Verknüpfungen für den aktuellen Mac neu an. Die Skills kommen aus dem Backup. Das gilt für Sicherungen, die mit einer Version erstellt wurden, die diese Verknüpfungen erfasst.

Wenn Codex Monitor im Programmeordner deines Benutzerordners installiert ist, sichert das Codex-ZIP auch die Hintergrund-App. Im Bereich **Codex Monitor** kannst du die mitgelieferte App auch ohne ZIP installieren und bei macOS anmelden. Enthält das gewählte Backup die Hintergrund-App, kannst du sie per Häkchen in die Wiederherstellung unter **Gesamtes Backup** aufnehmen. Falls macOS eine Freigabe verlangt, aktiviere **Codex Monitor** unter **Systemeinstellungen → Allgemein → Anmeldeobjekte & Erweiterungen → Hintergrundaktivität von Apps**.

- Unter **Codex wiederherstellen** wählst du ein vorhandenes Codex-ZIP. Du kannst eine Datei, einen Skill, ein Plugin oder alle unterstützten Bestandteile wiederherstellen. Die App schreibt sie an die üblichen Orte im Benutzerordner und sichert vorhandene Dateien oder Ordner vor dem Ersetzen.
- Unter **MCP-Wiederherstellung** öffnet die App das gewählte Skript im Terminal. Sie sucht zuerst im ersten und dann im zweiten Sicherungsordner. Starter, Hilfsdateien und Archiv gehören in denselben Ordner. Die [MCP-Anleitungen](MCP-Wiederherstellung/MCP-Server-Ort.md) beschreiben die Voraussetzungen, etwa Node.js, Xcode Command Line Tools, Anmeldung in Apple Mail und macOS-Berechtigungen.
- Mit **MCP-Server-Ort ändern …** kannst du über den installierten Starthelfer einen anderen gemeinsamen Server-Ordner auswählen. Starte Codex anschließend neu.

Auf einem neuen Mac überträgst du deine Sicherungsordner separat und wählst ihre neuen Orte in der App aus. Ein vorhandenes Codex-ZIP kannst du auch ohne eingerichtete Sicherungsziele öffnen. Das Release enthält die App und ihre Skripte. Archive, Mail-Zugangsdaten und lokale Einstellungen bleiben bei dir. Eine vollständige Wiederherstellung auf einem neuen Mac wurde bisher nicht durchgängig getestet.

Im Menü **Darstellung** stehen System, Glass, Elfenbein und Herbst zur Auswahl. Bedienelemente mit Liquid Glass setzen macOS 26 oder neuer voraus. Ab macOS 27 reagieren die nativen Glasbuttons auf Mausbewegungen.

## Lokale Codex-Chats sichern und wiederherstellen

Unter **Chats → Chats sichern …** kannst du einen lokalen Chat auswählen. Über **Sammelsicherung** sicherst du alle aktiven oder alle archivierten Chats auf einmal. Die Sicherung enthält die Original-Sitzungsdatei mit dem Gesprächsverlauf. Mit **Markdown-Lesekopie mitsichern** legst du zusätzlich eine lesbare Datei ab.

Wähle unter **Chat wiederherstellen …** den Sicherungsordner eines einzelnen Chats oder seine Sitzungsdatei (`.jsonl` oder `.jsonl.zst`). Codex Restore stellt die Sitzung lokal wieder her und öffnet sie in Codex, wenn es verfügbar ist. Eine vorhandene Sitzung mit derselben ID bleibt erhalten.

## Lizenz

[GNU GPL v3.0](LICENSE)
