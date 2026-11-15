# Pixelmator Pro MCP wiederherstellen

Pixelmator Pro, Node.js sowie Codex installieren und den gewünschten gemeinsamen MCP-Server-Ordner bereithalten. Danach `Wiederherstellen.command` doppelklicken. Das Skript prüft die Prüfsumme, stellt den Server unter `MCP-Server/PixelmatorPro` wieder her und registriert ihn in Codex. Anschließend Codex neu starten und angefragte macOS-Berechtigungen freigeben.

Vorhandene Installationen und Registrierungen werden beibehalten. Falls Codex bei der Wiederherstellung fehlt, den Server später mit dem Pfad `MCP-Server/PixelmatorPro/node_modules/pixelmator-pro-mcp/dist/index.js` und Node.js registrieren. Die Wiederherstellung auf einem neuen Mac wurde noch nicht praktisch getestet.

## Gemeinsamer MCP-Server-Ordner

Beim ersten Wiederherstellen wählst du den gemeinsamen MCP-Server-Ordner einmal aus. Alle vier MCPs verwenden diesen Ort. Nach einem Umzug kann er mit `MCP-Server-Ort ändern.command` im übergeordneten Wiederherstellungsordner neu gewählt werden. Danach Codex neu starten.
