# Gemeinsamer MCP-Server-Ordner

Die MCPs für Mail, PhotoCraft, WordCraft und Pixelmator Pro verwenden einen gemeinsamen Speicherort. Der zentrale Starthelfer liest ihn aus `~/.config/mcp-server/root`. Der Starthelfer liegt unter `~/.local/bin/mcp-server-start`.

## Ordner verschieben

1. Den gesamten Ordner `MCP-Server` an den gewünschten Ort verschieben.
2. In diesem Wiederherstellungsordner `MCP-Server-Ort ändern.command` doppelklicken und den verschobenen Ordner auswählen.
3. Codex neu starten. Die MCP-Einträge verwenden dann den neuen Ort.

Wenn der Ordner auf einem externen Laufwerk liegt, muss dieses bei der Nutzung verbunden sein.

## Neuer Mac

Ein Wiederherstellungsskript doppelklicken und beim ersten Mal den gemeinsamen MCP-Server-Ordner auswählen. Die weiteren Skripte verwenden anschließend denselben Ort. Bestehende MCP-Registrierungen bleiben bei der Wiederherstellung unverändert; falls nötig, den alten Eintrag in Codex auf den zentralen Starthelfer umstellen. Zugangsdaten und macOS-Berechtigungen werden gesondert behandelt, wie in den jeweiligen Anleitungen beschrieben.

Die jüngsten Sicherungen wurden nach der Umstellung erstellt und an beiden Orten verglichen. Eine vollständige Wiederherstellung auf einem neuen Mac wurde noch nicht durchgeführt.

Das öffentliche Mail-MCP-Repository bleibt unabhängig vom persönlichen MCP-Ordner. Dort wurde die verdeckte Passwortübergabe für die Wiederherstellung korrigiert.
