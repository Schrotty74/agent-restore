# WordCraft MCP wiederherstellen

1. Codex installieren und den gewünschten gemeinsamen MCP-Server-Ordner bereithalten.
2. `Wiederherstellen.command` doppelklicken. Das Skript prüft die Sicherung und installiert App und MCP. Vorhandene Installationen und MCP-Registrierungen bleiben unverändert.
3. Codex neu starten und die angefragten macOS-Berechtigungen freigeben.

Der Starthelfer stellt die Werkzeuge bereit und öffnet WordCraft beim ersten Werkzeugaufruf. Ist WordCraft bereits ohne Steuerung geöffnet, die App schließen und erneut versuchen.

Falls Codex bei der Wiederherstellung noch nicht installiert war, den MCP danach im Terminal registrieren:

```sh
codex mcp add wordcraft-app -- /bin/bash -c 'exec "$HOME/.local/bin/mcp-server-start" run wordcraft-app'
```

Die Sicherung enthält App und MCP, aber keine persönlichen Dokumente. Eine vollständige Wiederherstellung auf einem neuen Mac wurde noch nicht praktisch getestet.

## Gemeinsamer MCP-Server-Ordner

Beim ersten Wiederherstellen wählst du den gemeinsamen MCP-Server-Ordner einmal aus. Alle vier MCPs verwenden diesen Ort. Nach einem Umzug kann er mit `MCP-Server-Ort ändern.command` im übergeordneten Wiederherstellungsordner neu gewählt werden. Danach Codex neu starten.
