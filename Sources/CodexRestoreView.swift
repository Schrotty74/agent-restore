import AppKit
import SwiftUI
import UniformTypeIdentifiers

private struct BackupItem: Codable, Identifiable, Hashable {
    let id: String
    let label: String
    let provider: String?
    let category: String?
}

private struct RestoreResult: Decodable {
    let destination: String
    let previous: String?
    let monitorMessage: String?
    let hint: String?
}

private struct RestoreAllResult: Decodable {
    let count: Int
    let previous: [String]
    let monitorMessage: String?
    let hint: String?
}

private struct RestorePreview: Decodable {
    let new: Int
    let changed: Int
    let newer: Int
    let kept: Int
    let localOnly: Int
    let same: Int

    var text: String {
        var lines: [String] = []
        if new > 0 { lines.append("Neu: \(new)") }
        if changed > 0 { lines.append("Geändert: \(changed)") }
        if newer > 0 { lines.append("Bei dir neuer, wird trotzdem ersetzt: \(newer)") }
        if kept > 0 { lines.append("Bei dir neuer, bleibt erhalten: \(kept)") }
        if localOnly > 0 { lines.append("Nur bei dir vorhanden: \(localOnly) (danach nur noch in der Sicherheitskopie)") }
        if lines.isEmpty { return "Alle verglichenen Dateien sind identisch (\(same))." }
        lines.append("Unverändert: \(same)")
        return "Dateien im Vergleich:\n" + lines.joined(separator: "\n")
    }
}

private enum RestoreScope: CaseIterable, Identifiable {
    case openArchive, selection, archive
    var id: Self { self }
}

struct CodexRestoreView: View {
    private static let monitorID = "Applications/Codex Monitor.app"
    @Environment(\.dismiss) private var dismiss
    @Environment(BackupModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("backupTheme") private var theme = BackupTheme.system
    @AppStorage("localBackupFolder") private var localBackupFolder = ""
    @AppStorage("secondBackupFolder") private var secondBackupFolder = ""
    @State private var archive: URL?
    @State private var items: [BackupItem] = []
    @State private var category = "files"
    @State private var selected: String?
    @State private var includeMonitor = false
    @State private var busy = false
    @State private var confirm = false
    @State private var confirmAll = false
    @State private var showMessage = false
    @State private var message = ""
    @State private var previewText = ""
    @State private var safetyCopies: [String] = []
    @State private var confirmCleanup = false
    @State private var messageTitle = "Wiederherstellung"

    private var safetyCopyCount: String {
        safetyCopies.count == 1 ? "1 Sicherheitskopie" : "\(safetyCopies.count) Sicherheitskopien"
    }
    private var detectedProvider: AIProvider? {
        guard let raw = items.first?.provider else { return nil }
        return AIProvider(rawValue: raw)
    }
    private var archiveProviderName: String {
        detectedProvider?.displayName ?? "KI"
    }
    private var showsMonitorTab: Bool {
        detectedProvider == nil || detectedProvider == .codex
    }
    private var palette: ThemePalette? { theme.palette(isDark: colorScheme == .dark) }
    private var itemName: String { items.first(where: { $0.id == selected })?.label ?? "Bestandteil" }
    private var showingMonitor: Bool { category == "monitor" && showsMonitorTab }
    private var archiveHasMonitor: Bool { items.contains { $0.id == Self.monitorID } }
    private var filteredItems: [BackupItem] {
        items.filter { item in
            let itemCategory = item.category ?? {
                if item.id.hasPrefix(".codex/skills/") { return "skills" }
                if item.id.hasPrefix(".codex/plugins/") { return "plugins" }
                if item.id == Self.monitorID { return "monitor" }
                return "files"
            }()
            switch category {
            case "skills": return itemCategory == "skills"
            case "plugins": return itemCategory == "plugins"
            default: return itemCategory == "files"
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section("Aktionen") {
                    ForEach(RestoreScope.allCases) { scope in
                        LabeledContent(restoreLabel(scope)) {
                            restoreAction(scope)
                                .disabled(busy || (scope == .selection && !showingMonitor && selected == nil))
                        }
                    }
                    if busy { ProgressView().controlSize(.small) }
                    if archiveHasMonitor {
                        Toggle("Codex Monitor bei „Alles wiederherstellen“ einschließen", isOn: $includeMonitor)
                            .toggleStyle(.checkbox)
                            .disabled(busy)
                    }
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .scrollDisabled(true)
            .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: 12) {
                Picker("Bereich", selection: $category) {
                    Text("Dateien").tag("files")
                    Text("Skills").tag("skills")
                    Text("Plugins").tag("plugins")
                    if showsMonitorTab {
                        Text("Codex Monitor").tag("monitor")
                    }
                }
                .pickerStyle(.segmented)
                .tint(palette?.tint ?? Color(nsColor: .controlAccentColor))
                .labelsHidden()
                .disabled(busy)
                .onChange(of: category) { _, _ in selected = nil }

                if showingMonitor {
                    ContentUnavailableView("Codex Monitor", systemImage: "gearshape",
                        description: Text("Installiert die mitgelieferte Hintergrund-App und meldet den Dienst bei macOS an. Ein ZIP ist dafür optional."))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if archive == nil {
                    ContentUnavailableView("KI-Sicherung auswählen", systemImage: "archivebox",
                        description: Text("Öffne ein Codex-, Antigravity- oder Claude-ZIP, um Dateien, Skills und Plugins wiederherzustellen."))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if filteredItems.isEmpty, !busy {
                    ContentUnavailableView("Keine Bestandteile in diesem Bereich", systemImage: "archivebox")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    restoreItemList
                        .disabled(busy)
                }
            }
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

            HStack {
                Text("Vorhandene Dateien werden vor dem Ersetzen gesichert.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Aufräumen …") { findSafetyCopies() }
                    .nativeRestoreGlass()
                    .help("Alte Sicherheitskopien früherer Wiederherstellungen in den Papierkorb legen")
                    .disabled(busy)
                Button("Schließen") { dismiss() }
                    .nativeRestoreGlass()
                    .disabled(busy)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
        }
        .frame(minWidth: 540, idealWidth: 620, maxWidth: 720, minHeight: 500, idealHeight: 640, maxHeight: 760)
        .backupWindowTheme(theme)
        .onAppear { model.restoreWindowOpen = true }
        .onDisappear { model.restoreWindowOpen = false }
        .alert(showingMonitor ? "Codex Monitor wiederherstellen?" : "Bestandteil wiederherstellen?", isPresented: $confirm) {
            Button("Abbrechen", role: .cancel) {}
            Button("Wiederherstellen") { restore() }
        } message: {
            if showingMonitor {
                Text("Codex Monitor wird installiert und bei macOS als Hintergrunddienst angemeldet. Eine vorhandene Monitor-App wird vorher gesichert.")
            } else {
                Text("\(itemName) wird aus dem ausgewählten Backup wiederhergestellt. Ein vorhandenes Ziel wird vorher gesichert. \(archiveProviderName) danach bei Bedarf neu starten.\n\n\(previewText)")
            }
        }
        .alert("Gesamte \(archiveProviderName)-Sicherung wiederherstellen?", isPresented: $confirmAll) {
            Button("Abbrechen", role: .cancel) {}
            Button("Alles wiederherstellen") { restoreAll() }
        } message: {
            Text("Skills, Plugins, Einstellungen und die übrigen enthaltenen \(archiveProviderName)-Dateien werden ersetzt. Vorhandene Stände werden vorher gesichert. Starte \(archiveProviderName) danach neu."
                 + (archiveHasMonitor && includeMonitor ? " Codex Monitor wird ebenfalls installiert und angemeldet." : "")
                 + "\n\n" + previewText)
        }
        .alert("\(safetyCopyCount) in den Papierkorb legen?", isPresented: $confirmCleanup) {
            Button("Abbrechen", role: .cancel) {}
            Button("In den Papierkorb", role: .destructive) { trashSafetyCopies() }
        } message: {
            Text("Gesichert vor früheren Wiederherstellungen. Im Papierkorb bleibt alles, bis du ihn leerst.")
        }
        .alert(messageTitle, isPresented: $showMessage) {
            Button("OK", role: .cancel) {}
        } message: { Text(message) }
    }

    private var restoreItemList: some View {
        let visibleItems = filteredItems
        let rowHeight: CGFloat = 28

        return List(visibleItems, selection: $selected) { item in
            let label = item.label.replacingOccurrences(of: "Skill: ", with: "")
                .replacingOccurrences(of: "Plugin: ", with: "")
            Text(label)
                .lineLimit(1)
                .help(label)
                .tag(item.id)
        }
        .listStyle(.inset)
        .alternatingRowBackgrounds(.disabled)
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, rowHeight)
        .frame(maxHeight: .infinity)
        .themePanel(glass: false, dark: colorScheme == .dark, radius: 12, palette: palette)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func restoreLabel(_ scope: RestoreScope) -> String {
        switch scope {
        case .openArchive: archive?.lastPathComponent ?? "Kein Backup ausgewählt"
        case .selection: showingMonitor ? "Codex Monitor" : "Ausgewählter Bestandteil"
        case .archive: "Gesamtes Backup"
        }
    }

    private func restoreAction(_ scope: RestoreScope) -> some View {
        let isMonitor = scope == .selection && showingMonitor
        let label = scope == .openArchive ? "Backup auswählen …" : (isMonitor ? "Installieren …" : "Wiederherstellen …")
        return Button(label) {
            switch scope {
            case .openArchive: chooseArchive()
            case .selection:
                if isMonitor { confirm = true }
                else if let selected { loadPreview(selected) { confirm = true } }
            case .archive:
                if items.isEmpty { chooseArchive() } else { loadPreview("--all") { confirmAll = true } }
            }
        }
        .nativeRestoreGlass()
        .accessibilityLabel(scope == .openArchive ? "Backup auswählen" : (isMonitor ? "Codex Monitor installieren" : "\(restoreLabel(scope)) wiederherstellen"))
    }

    private func chooseArchive() {
        let panel = NSOpenPanel()
        panel.title = "KI-Sicherung auswählen"
        panel.allowedContentTypes = [.zip]
        panel.allowsMultipleSelection = false
        panel.directoryURL = [localBackupFolder, secondBackupFolder]
            .compactMap(RestorePaths.backupFolder)
            .first { FileManager.default.fileExists(atPath: $0.path) }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        archive = url; items = []; selected = nil; includeMonitor = false; busy = true
        runHelper(["list", url.path]) { data in
            do {
                let decoded = try JSONDecoder().decode([BackupItem].self, from: data)
                items = decoded
                if category == "monitor", decoded.first?.provider != "codex" {
                    category = "files"
                }
            } catch {
                message = "Die Liste konnte nicht gelesen werden."
                showMessage = true
            }
        }
    }

    private func loadPreview(_ selection: String, then ask: @escaping () -> Void) {
        guard let archive else { return }
        busy = true
        runHelper(["preview", archive.path, selection]) { data in
            if selection == ".claude/mcp-servers-backup.json" || selection == ".claude.json" {
                previewText = "Die MCP-Einträge werden in ~/.claude.json eingefügt. Deine anderen Server bleiben, "
                    + "gleichnamige werden durch die aus der Sicherung ersetzt."
            } else {
                previewText = (try? JSONDecoder().decode(RestorePreview.self, from: data))?.text
                    ?? "Die Vorschau konnte nicht gelesen werden."
            }
            ask()
        }
    }

    private func findSafetyCopies() {
        busy = true
        runHelper(["copies"]) { data in
            safetyCopies = (try? JSONDecoder().decode([String].self, from: data)) ?? []
            if safetyCopies.isEmpty {
                message = "Keine alten Sicherheitskopien gefunden."
                showMessage = true
            } else {
                confirmCleanup = true
            }
        }
    }

    private func trashSafetyCopies() {
        let paths = safetyCopies
        safetyCopies = []
        busy = true
        Task {
            let failed = await Task.detached(priority: .userInitiated) {
                var errors = 0
                for path in paths {
                    do { try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: nil) }
                    catch { errors += 1 }
                }
                return errors
            }.value
            busy = false
            let moved = paths.count - failed
            messageTitle = "Aufräumen"
            message = moved == 1 ? "1 Sicherheitskopie liegt im Papierkorb." : "\(moved) Sicherheitskopien liegen im Papierkorb."
            if failed > 0 { message += "\nNicht verschoben: \(failed)" }
            showMessage = true
        }
    }

    private func restore() {
        let arguments: [String]
        if showingMonitor {
            arguments = ["install-monitor"]
        } else {
            guard let archive, let selected else { return }
            arguments = ["restore", archive.path, selected]
        }
        busy = true
        runHelper(arguments) { data in
            do {
                let result = try JSONDecoder().decode(RestoreResult.self, from: data)
                message = "Wiederhergestellt: \(result.destination)"
                if let previous = result.previous { message += "\n\nVorheriger Stand gesichert: \(previous)" }
                if let monitorMessage = result.monitorMessage { message += "\n\n" + monitorMessage }
                if let hint = result.hint { message += "\n\n" + hint }
            } catch {
                message = "Das Ergebnis konnte nicht gelesen werden."
            }
            showMessage = true
        }
    }

    private func restoreAll() {
        guard let archive, !items.isEmpty else { return }
        busy = true
        let options = archiveHasMonitor && includeMonitor ? [] : ["--without-monitor"]
        runHelper(["restore-all", archive.path] + options) { data in
            do {
                let result = try JSONDecoder().decode(RestoreAllResult.self, from: data)
                message = "\(result.count) Bestandteile wiederhergestellt."
                if !result.previous.isEmpty {
                    message += "\n\nVorherige Stände gesichert:\n" + result.previous.joined(separator: "\n")
                }
                if let monitorMessage = result.monitorMessage { message += "\n\n" + monitorMessage }
                message += "\n\nBitte \(archiveProviderName) neu starten."
                if let hint = result.hint { message += "\n\n" + hint }
            } catch {
                message = "Das Ergebnis konnte nicht gelesen werden."
            }
            showMessage = true
        }
    }

    private func runHelper(_ arguments: [String], success: @escaping (Data) -> Void) {
        model.restoring = true
        messageTitle = arguments == ["copies"] ? "Aufräumen" : "Wiederherstellung"
        let script = RestorePaths.bundledScript("codex-einzeln-wiederherstellen.py")
        DispatchQueue.global(qos: .userInitiated).async {
            let process = Process()
            let pipe = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = ["python3", "-B", script.path] + arguments
            var env = ProcessInfo.processInfo.environment
            env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
            process.environment = env
            process.standardOutput = pipe
            process.standardError = pipe
            do {
                try process.run()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                DispatchQueue.main.async {
                    busy = false
                    model.restoring = false
                    if process.terminationStatus == 0 {
                        success(data)
                    } else {
                        message = String(decoding: data, as: UTF8.self)
                        showMessage = true
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    busy = false
                    model.restoring = false
                    message = error.localizedDescription
                    showMessage = true
                }
            }
        }
    }
}
