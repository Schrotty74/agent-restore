# PhotoCraft MCP wiederherstellen

1. Codex installieren und den gewünschten gemeinsamen MCP-Server-Ordner bereithalten.
2. `Wiederherstellen.command` doppelklicken. Das Skript prüft die Sicherung und installiert App und MCP. Vorhandene Installationen werden nicht überschrieben. Eine bestehende MCP-Registrierung bleibt unverändert.
3. Codex nach der Einrichtung neu starten und die von macOS angefragten Berechtigungen freigeben.

Die Sicherung enthält die App und den MCP, aber keine persönlichen Dokumente oder Verbindungsschlüssel. Die Wiederherstellung auf einem neuen Mac wurde noch nicht praktisch getestet.

## PhotoCraft-Verbindungsschlüssel

Auf dem neuen Mac einmal im Terminal ausführen. Dabei wird nur dann ein neuer Schlüssel angelegt, wenn noch keiner existiert:

```sh
mkdir -p "$HOME/Library/Application Support/PhotoCraft MCP/private"
chmod 700 "$HOME/Library/Application Support/PhotoCraft MCP/private"
(umask 077; set -C; openssl rand -hex 32 > "$HOME/Library/Application Support/PhotoCraft MCP/private/control.token")
```

Das `Bilder`-Verzeichnis wird für PhotoCraft zum Lesen und Schreiben freigegeben. Die App öffnet sich beim ersten Werkzeugaufruf. Falls PhotoCraft bereits ohne Steuerung läuft, die App schließen und erneut versuchen.

Falls Codex bei der Wiederherstellung noch nicht installiert war, danach im Terminal registrieren:

```sh
codex mcp add photocraft -- /bin/bash -c 'exec "$HOME/.local/bin/mcp-server-start" run photocraft'
```

## Gemeinsamer MCP-Server-Ordner

Beim ersten Wiederherstellen wählst du den gemeinsamen MCP-Server-Ordner einmal aus. Alle vier MCPs verwenden diesen Ort. Nach einem Umzug kann er mit `MCP-Server-Ort ändern.command` im übergeordneten Wiederherstellungsordner neu gewählt werden. Danach Codex neu starten.
