import Foundation
import Observation
import UserNotifications

enum RestorePaths {
    static func folder(_ path: String) -> URL? {
        guard path.hasPrefix("/") else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    static func backupFolder(_ path: String) -> URL? {
        guard let folder = folder(path)?.standardizedFileURL else { return nil }
        return folder.lastPathComponent == "MCP-Wiederherstellung"
            ? folder.deletingLastPathComponent()
            : folder
    }

    static func bundledScript(_ name: String) -> URL {
        Bundle.main.bundleURL
            .appendingPathComponent("Contents/Resources/Scripts", isDirectory: true)
            .appendingPathComponent(name)
    }
}

enum RestoreTarget: String, CaseIterable, Identifiable {
    case mail = "Apple Mail", photo = "PhotoCraft", word = "WordCraft", pixel = "Pixelmator Pro"
    var id: Self { self }
    var folder: String {
        switch self {
        case .mail: "MCP.AppleMail"
        case .photo: "MCP.PhotoCraft"
        case .word: "MCP.WordCraft"
        case .pixel: "MCP.PixelmatorPro"
        }
    }
    var script: String { self == .mail ? "MCP Wiederherstellen.command" : "Wiederherstellen.command" }
}

// Without this macOS shows no banner while the app itself is in front.
private final class BannerDelegate: NSObject, UNUserNotificationCenterDelegate, Sendable {
    static let shared = BannerDelegate()

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}

@Observable final class BackupModel {
    var running = false
    var restoreWindowOpen = false
    var restoring = false
    var state = "Bereit"
    var detail = "KI-Assistenten und MCPs sichern."
    var output = ""
    var success: Bool? = nil

    private struct Job {
        let script: String
        var arguments: [String] = []
        var environment: [String: String] = [:]
        let preparing, done, doneDetail, failed: String
    }

    func start(local: URL, second: URL?, providers: [AIProvider], includeMCPs: Bool) {
        var environment = ["CODEX_RESTORE_LOCAL": local.path,
                           "CODEX_RESTORE_PROVIDERS": providers.map(\.rawValue).joined(separator: ","),
                           "CODEX_RESTORE_INCLUDE_MCPS": includeMCPs ? "1" : "0"]
        environment["CODEX_RESTORE_CLOUD"] = second?.path
        run(Job(script: "alle-codex-mcp-backups.py", environment: environment,
                preparing: "Sicherung wird vorbereitet …", done: "Sicherung abgeschlossen",
                doneDetail: second == nil ? "Die lokale Sicherung wurde geprüft." : "Die Sicherungen wurden an beiden Orten geprüft.",
                failed: "Sicherung angehalten"), state: "Sicherung läuft")
    }

    // Restores the newest ZIPs into a temporary folder; real files stay untouched.
    func check(folder: URL) {
        run(Job(script: "simulate-restore.py", arguments: [folder.path, "--skip-missing"],
                preparing: "Die neuesten Sicherungen werden probeweise wiederhergestellt …",
                done: "Sicherung ist in Ordnung",
                doneDetail: "Die Probe-Wiederherstellung war erfolgreich. Deine Dateien wurden nicht verändert.",
                failed: "Prüfung fehlgeschlagen"), state: "Prüfung läuft")
    }

    private func run(_ job: Job, state runningState: String) {
        guard !running else { return }
        running = true
        state = runningState
        detail = job.preparing
        output = ""
        success = nil
        UNUserNotificationCenter.current().delegate = BannerDelegate.shared
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        let script = RestorePaths.bundledScript(job.script)
        DispatchQueue.global(qos: .userInitiated).async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = ["python3", "-B", "-u", script.path] + job.arguments
            var env = ProcessInfo.processInfo.environment
            env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
            env.merge(job.environment) { _, new in new }
            if job.environment["CODEX_RESTORE_CLOUD"] == nil { env["CODEX_RESTORE_CLOUD"] = nil }
            process.environment = env
            process.currentDirectoryURL = script.deletingLastPathComponent()
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe
            do {
                try process.run()
                let reader = pipe.fileHandleForReading
                var pending = Data()
                while true {
                    let data = reader.availableData
                    if data.isEmpty { break }
                    pending.append(data)
                    guard let newline = pending.lastIndex(of: 0x0A) else { continue }
                    let text = String(decoding: pending[...newline], as: UTF8.self)
                    pending.removeSubrange(...newline)
                    DispatchQueue.main.async {
                        self.output += text
                        if let line = text.split(separator: "\n").last { self.detail = String(line) }
                    }
                }
                let trailingOutput = String(decoding: pending, as: UTF8.self)
                process.waitUntilExit()
                let ok = process.terminationReason == .exit && process.terminationStatus == 0
                DispatchQueue.main.async {
                    self.output += trailingOutput
                    self.running = false
                    self.success = ok
                    self.state = ok ? job.done : job.failed
                    self.detail = ok ? job.doneDetail : "Bitte prüfe die Meldung unten."
                    self.notify()
                }
            } catch {
                DispatchQueue.main.async {
                    self.running = false
                    self.success = false
                    self.state = "Start nicht möglich"
                    self.detail = "Das Skript konnte nicht gestartet werden."
                    self.output = error.localizedDescription
                    self.notify()
                }
            }
        }
    }

    private func notify() {
        let content = UNMutableNotificationContent()
        content.title = state
        content.body = detail
        content.sound = .default
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }
}
