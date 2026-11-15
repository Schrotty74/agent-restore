# MCP wiederherstellen

Die drei Dateien dieses Installers und das korrigierte verschlüsselte MCP-Backup müssen im selben Ordner liegen. Auf dem neuen Mac macOS, Codex, Node.js ab 20 und die Xcode Command Line Tools bereitstellen. Der Installer benötigt Internet für die Projektabhängigkeiten.

`MCP Wiederherstellen.command` doppelklicken und das Backup-Passwort im macOS-Fenster eingeben. Der Installer kopiert die Quellen, baut den MCP, übernimmt die Konfiguration und ergänzt fehlende Schlüsselbund-Einträge. Er lässt vorhandene Dateien, Einträge und eine vorhandene MCP-Registrierung bestehen. Bei einem Abbruch die Meldung im Fenster beachten; bereits abgeschlossene Schritte bleiben bestehen.

Die Gmail-Konten auf dem neuen Mac zuvor in Apple Mail anmelden. macOS-Berechtigungen und Schlüsselbund-Abfragen persönlich bestätigen. Danach Codex neu starten und die Konten lesend prüfen. Die Anmeldung an Apple Mail und macOS-Freigaben können nicht aus dem Backup übertragen werden.

Die ausführliche Anleitung liegt zusätzlich im verschlüsselten Backup unter `source/RESTORE.md`. Ein normaler ChatGPT-Web- oder Handy-Chat kann keinen lokalen MCP starten.

Der Installer wurde mit simulierten Dateien und Befehlen auf Neuinstallation, vorhandene Einrichtung und ungültige Zugangsdaten geprüft. Eine vollständige Wiederherstellung auf einem neuen Mac wurde noch nicht praktisch getestet.

## Gemeinsamer MCP-Server-Ordner

Beim ersten Wiederherstellen wählst du den gemeinsamen MCP-Server-Ordner einmal aus. Alle vier MCPs verwenden diesen Ort. Nach einem Umzug kann er mit `MCP-Server-Ort ändern.command` im übergeordneten Wiederherstellungsordner neu gewählt werden. Danach Codex neu starten.
