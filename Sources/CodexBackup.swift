import SwiftUI
import AppKit
import Observation
import UniformTypeIdentifiers

private enum RestorePaths {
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

@Observable final class BackupModel {
    var running = false
    var restoreWindowOpen = false
    var restoring = false
    var state = "Bereit"
    var detail = "Codex und alle vier MCPs sichern."
    var output = ""
    var success: Bool? = nil

    func start(local: URL, second: URL?) {
        guard !running else { return }
        running = true
        state = "Sicherung läuft"
        detail = "Sicherung wird vorbereitet …"
        output = ""
        success = nil
        let script = RestorePaths.bundledScript("alle-codex-mcp-backups.py")
        DispatchQueue.global(qos: .userInitiated).async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = ["python3", "-u", script.path]
            var env = ProcessInfo.processInfo.environment
            env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
            env["CODEX_RESTORE_LOCAL"] = local.path
            env["CODEX_RESTORE_CLOUD"] = second?.path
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
                    self.state = ok ? "Sicherung abgeschlossen" : "Sicherung angehalten"
                    if ok {
                        self.detail = second == nil ? "Die lokale Sicherung wurde geprüft." : "Die Sicherungen wurden an beiden Orten geprüft."
                    } else {
                        self.detail = "Bitte prüfe die Meldung unten."
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    self.running = false
                    self.success = false
                    self.state = "Start nicht möglich"
                    self.detail = "Das Sicherungsskript konnte nicht gestartet werden."
                    self.output = error.localizedDescription
                }
            }
        }
    }
}

private enum BackupTheme: String, CaseIterable {
    case system, glass, ivory, autumn

    var label: String {
        switch self {
        case .system: "System"
        case .glass: "Glass"
        case .ivory: "Elfenbein"
        case .autumn: "Herbst"
        }
    }

    func palette(isDark: Bool) -> ThemePalette? {
        switch (self, isDark) {
        case (.ivory, _):
            ThemePalette(start: 0xFFFCF4, end: 0xF5ECD9, panel: 0xFFFEFA,
                         border: 0xD9CBAE, text: 0x392E22, accent: 0x76501D, action: 0x76501D)
        case (.autumn, false):
            ThemePalette(start: 0xFBECDA, end: 0xEBC3A0, panel: 0xFFF3E5,
                         border: 0xDBAB85, text: 0x41271D, accent: 0x9C3D20, action: 0x9C3D20)
        case (.autumn, true):
            ThemePalette(start: 0x622718, end: 0x2C1615, panel: 0x4B221B,
                         border: 0x995337, text: 0xFFF0DF, accent: 0xFFB477, action: 0xA84526)
        default:
            nil
        }
    }
}

private struct ThemePalette {
    let start: UInt32
    let end: UInt32
    let panel: UInt32
    let border: UInt32
    let text: UInt32
    let accent: UInt32
    let action: UInt32

    var ink: Color { color(text) }
    var tint: Color { color(accent) }
    var buttonTint: Color { color(action) }
    var surface: Color { color(panel) }
    var outline: Color { color(border) }
    var background: LinearGradient {
        LinearGradient(colors: [color(start), color(end)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    private func color(_ rgb: UInt32) -> Color {
        Color(red: Double((rgb >> 16) & 0xFF) / 255,
              green: Double((rgb >> 8) & 0xFF) / 255,
              blue: Double(rgb & 0xFF) / 255)
    }
}

struct ContentView: View {
    @Environment(BackupModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @State private var restoreTarget: RestoreTarget?
    @State private var confirmRestore = false
    @State private var restoreError = false
    @AppStorage("backupTheme") private var theme = BackupTheme.system
    @AppStorage("localBackupFolder") private var localBackupFolder = ""
    @AppStorage("secondBackupFolder") private var secondBackupFolder = ""
    @Environment(\.colorScheme) private var colorScheme
    private var isDark: Bool { colorScheme == .dark }
    private var palette: ThemePalette? { theme.palette(isDark: isDark) }
    private var ink: Color { palette?.ink ?? (isDark ? .white : Color(red: 0.08, green: 0.12, blue: 0.19)) }
    private var accent: Color { palette?.tint ?? .cyan }
    private func secondaryInk(_ opacity: Double) -> Color {
        ink.opacity(palette == nil ? opacity : 0.85)
    }
    var body: some View {
        ZStack {
            if let palette {
                palette.background.ignoresSafeArea()
            } else if theme == .glass {
                WindowGlassBackground().ignoresSafeArea()
            } else {
                SystemWindowBackground().ignoresSafeArea()
            }
            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 14) {
                    Image(systemName: "externaldrive.badge.checkmark")
                        .font(.system(size: 27, weight: .medium)).foregroundStyle(accent)
                        .frame(width: 56, height: 56)
                        .themeIcon(palette: palette)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Codex Restore").font(.system(size: 25, weight: .bold))
                        Text("Sicherung für Codex und MCPs").font(.subheadline).foregroundStyle(secondaryInk(0.65))
                    }
                    Spacer(minLength: 8)
                    Picker("Darstellung", selection: $theme) {
                        ForEach(BackupTheme.allCases, id: \.self) { option in
                            Text(option.label).tag(option)
                        }
                    }.pickerStyle(.menu)
                      .accessibilityLabel("Darstellung")
                }
                HStack(spacing: 12) {
                    destination("Lokale Sicherung", icon: "externaldrive", path: $localBackupFolder)
                    HStack(spacing: 6) {
                        destination("Zweite Sicherung", icon: "folder", path: $secondBackupFolder, optional: true)
                        if !secondBackupFolder.isEmpty {
                            Button {
                                secondBackupFolder = ""
                            } label: {
                                Label("Zweites Sicherungsziel entfernen", systemImage: "xmark.circle")
                                    .labelStyle(.iconOnly)
                            }
                            .buttonStyle(.borderless)
                            .help("Zweites Sicherungsziel entfernen")
                            .disabled(model.running || model.restoreWindowOpen || model.restoring)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Image(systemName: model.success == true ? "checkmark.circle.fill" : model.success == false ? "exclamationmark.circle.fill" : "shield.lefthalf.filled")
                            .foregroundStyle(model.success == false ? .orange : accent)
                        Text(model.state).font(.headline)
                        Spacer()
                        if model.running { ProgressView().controlSize(.small).tint(accent) }
                    }
                    Text(model.detail).font(.callout).foregroundStyle(secondaryInk(0.75)).fixedSize(horizontal: false, vertical: true)
                }
                .padding(18).frame(maxWidth: .infinity, alignment: .leading)
                .themePanel(glass: theme == .glass, dark: isDark, radius: 16, palette: palette)
                if !model.output.isEmpty {
                    ScrollView {
                        Text(model.output).font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                            .foregroundStyle(secondaryInk(0.68)).frame(maxWidth: .infinity, alignment: .leading)
                    }.frame(height: 100).padding(12)
                        .themePanel(glass: theme == .glass, dark: isDark, radius: 12, palette: palette)
                }
                VStack(alignment: .leading, spacing: 12) {
                    Text("Codex · Apple Mail · PhotoCraft · WordCraft · Pixelmator Pro")
                        .font(.caption).foregroundStyle(secondaryInk(0.6))
                    HStack {
                        Button("Codex wiederherstellen") { openWindow(id: "codex-restore") }
                            .disabled(model.running || model.restoreWindowOpen || model.restoring)
                        Menu {
                            ForEach(RestoreTarget.allCases) { target in
                                Button(target.rawValue) {
                                    restoreTarget = target
                                    confirmRestore = true
                                }
                            }
                            Divider()
                            Button("MCP-Server-Ort ändern …") { openServerLocation() }
                        } label: {
                            Label("MCP-Wiederherstellung", systemImage: "arrow.uturn.backward")
                        }.disabled(model.running || model.restoreWindowOpen || model.restoring)
                        Spacer()
                        Button {
                            if let local = RestorePaths.backupFolder(localBackupFolder) {
                                model.start(local: local, second: RestorePaths.backupFolder(secondBackupFolder))
                            }
                        } label: {
                            Label(model.running ? "Läuft …" : "Backup starten", systemImage: "arrow.triangle.2.circlepath")
                                .fontWeight(.semibold).padding(.horizontal, 6).padding(.vertical, 4)
                        }
                        .backupButtonStyle(palette: palette)
                        .disabled(model.running || model.restoreWindowOpen || model.restoring ||
                                  localBackupFolder.isEmpty)
                    }
                }
            }.padding(28)
        }
        .foregroundStyle(ink)
        .ivoryContentAppearance(theme)
        .frame(minWidth: 560, idealWidth: 560, minHeight: 500)
        .alert("MCP wiederherstellen?", isPresented: $confirmRestore) {
            Button("Abbrechen", role: .cancel) { restoreTarget = nil }
            Button("Wiederherstellen") { openRestore() }
        } message: {
            Text("Das Wiederherstellungsskript für \(restoreTarget?.rawValue ?? "den MCP") wird im Terminal geöffnet. Beachte die Hinweise und Rückfragen dort.")
        }
        .alert("MCP-Skript nicht verfügbar", isPresented: $restoreError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Das Skript wurde nicht gefunden oder konnte nicht geöffnet werden. Prüfe, ob das Sicherungslaufwerk verbunden ist.")
        }
    }
    private func openServerLocation() {
        let script = RestorePaths.bundledScript("MCP-Server-Ort ändern.command")
        guard FileManager.default.isExecutableFile(atPath: script.path), NSWorkspace.shared.open(script) else {
            restoreError = true
            return
        }
    }
    private func openRestore() {
        guard let target = restoreTarget else { return }
        for path in [localBackupFolder, secondBackupFolder] {
            guard let root = RestorePaths.backupFolder(path) else { continue }
            let script = root.appendingPathComponent("MCP-Wiederherstellung", isDirectory: true)
                .appendingPathComponent(target.folder, isDirectory: true)
                .appendingPathComponent(target.script)
            if FileManager.default.isExecutableFile(atPath: script.path),
               NSWorkspace.shared.open(script) { return }
        }
        restoreError = true
    }

    private func destination(_ title: String, icon: String, path: Binding<String>, optional: Bool = false) -> some View {
        Button {
            let panel = NSOpenPanel()
            panel.title = title + " auswählen"
            panel.canChooseFiles = false
            panel.canChooseDirectories = true
            panel.directoryURL = RestorePaths.backupFolder(path.wrappedValue)
            if panel.runModal() == .OK, let selection = panel.url,
               let folder = RestorePaths.backupFolder(selection.path) {
                path.wrappedValue = folder.path
            }
        } label: {
            HStack(spacing: 9) {
                Image(systemName: icon).foregroundStyle(accent).frame(width: 32, height: 32)
                    .themeIcon(palette: palette)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.callout.weight(.medium))
                    Text(RestorePaths.backupFolder(path.wrappedValue)?.lastPathComponent ?? (optional ? "Optional · Ordner auswählen …" : "Ordner auswählen …"))
                        .font(.caption).lineLimit(1).truncationMode(.middle)
                }
                Spacer()
                Image(systemName: "chevron.up.chevron.down").font(.caption)
            }
            .padding(14).themePanel(glass: theme == .glass, dark: isDark, radius: 12, palette: palette)
        }
        .buttonStyle(.plain)
        .help(RestorePaths.backupFolder(path.wrappedValue)?.path ?? (title + " auswählen"))
        .disabled(model.running || model.restoreWindowOpen || model.restoring)
    }
}





private struct BackupItem: Codable, Identifiable, Hashable {
    let id: String
    let label: String
}
private struct RestoreResult: Decodable {
    let destination: String
    let previous: String?
}
private struct RestoreAllResult: Decodable {
    let count: Int
    let previous: [String]
}

private struct CodexRestoreView: View {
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
    @State private var busy = false
    @State private var confirm = false
    @State private var confirmAll = false
    @State private var showMessage = false
    @State private var message = ""
    private var palette: ThemePalette? { theme.palette(isDark: colorScheme == .dark) }
    private var itemName: String { items.first(where: { $0.id == selected })?.label ?? "Bestandteil" }
    private var filteredItems: [BackupItem] {
        items.filter { item in
            let skill = item.id.hasPrefix(".codex/skills/")
            let plugin = item.id.hasPrefix(".codex/plugins/")
            switch category {
            case "skills": return skill
            case "plugins": return plugin
            default: return !skill && !plugin
            }
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Codex wiederherstellen").font(.title2.weight(.semibold))
            Text("Wähle eine Codex-Sicherung und stelle Einzelnes oder alles wieder her.").foregroundStyle(.secondary)
            HStack {
                Button("Backup auswählen …", action: chooseArchive).disabled(busy)
                Text(archive?.lastPathComponent ?? "Kein Backup ausgewählt").lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                Spacer()
                if busy { ProgressView().controlSize(.small) }
            }
            Picker("Bereich", selection: $category) {
                Text("Dateien").tag("files")
                Text("Skills").tag("skills")
                Text("Plugins").tag("plugins")
            }.pickerStyle(.segmented)
              .onChange(of: category) { _, _ in selected = nil }
            List(filteredItems, selection: $selected) { item in
                Text(item.label.replacingOccurrences(of: "Skill: ", with: "").replacingOccurrences(of: "Plugin: ", with: ""))
                    .tag(item.id)
            }.frame(minHeight: 130)
                .scrollContentBackground(.hidden)
                .themePanel(glass: theme == .glass, dark: colorScheme == .dark, radius: 8, palette: palette)
            Text("Vorhandene Dateien oder Ordner werden vor dem Ersetzen gesichert.").font(.caption).foregroundStyle(.secondary)
            HStack {
                Button("Schließen") { dismiss() }.disabled(busy)
                Button("Alles wiederherstellen") { confirmAll = true }
                    .disabled(archive == nil || busy)
                Spacer()
                Button("Wiederherstellen") { confirm = true }
                    .restoreButtonStyle(palette: palette, glass: theme == .glass)
                    .disabled(selected == nil || busy)
            }
        }.padding(18).frame(minWidth: 520, minHeight: 340)
        .foregroundStyle(palette?.ink ?? .primary)
        .tint(palette?.tint)
        .ivoryContentAppearance(theme)
        .background {
            if let palette {
                palette.background.ignoresSafeArea()
            } else if theme == .glass {
                WindowGlassBackground().ignoresSafeArea()
            } else {
                SystemWindowBackground().ignoresSafeArea()
            }
        }
        .onAppear { model.restoreWindowOpen = true }
        .onDisappear { model.restoreWindowOpen = false }
        .alert("Bestandteil wiederherstellen?", isPresented: $confirm) {
            Button("Abbrechen", role: .cancel) {}
            Button("Wiederherstellen") { restore() }
        } message: {
            Text("\(itemName) wird aus dem ausgewählten Backup wiederhergestellt. Ein vorhandenes Ziel wird vorher gesichert. Codex danach bei Bedarf neu starten.")
        }
        .alert("Gesamte Codex-Sicherung wiederherstellen?", isPresented: $confirmAll) {
            Button("Abbrechen", role: .cancel) {}
            Button("Alles wiederherstellen") { restoreAll() }
        } message: {
            Text("Skills, Plugins, Einstellungen und die übrigen enthaltenen Codex-Dateien werden ersetzt. Vorhandene Stände werden vorher gesichert. Starte Codex danach neu.")
        }
        .alert("Wiederherstellung", isPresented: $showMessage) {
            Button("OK", role: .cancel) {}
        } message: { Text(message) }
    }
    private func chooseArchive() {
        let panel = NSOpenPanel()
        panel.title = "Codex-Sicherung auswählen"
        panel.allowedContentTypes = [.zip]
        panel.allowsMultipleSelection = false
        panel.directoryURL = [localBackupFolder, secondBackupFolder]
            .compactMap(RestorePaths.backupFolder)
            .first { FileManager.default.fileExists(atPath: $0.path) }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        archive = url; items = []; selected = nil; busy = true
        runHelper(["list", url.path]) { data in
            do { items = try JSONDecoder().decode([BackupItem].self, from: data) }
            catch { message = "Die Liste konnte nicht gelesen werden."; showMessage = true }
        }
    }
    private func restore() {
        guard let archive, let selected else { return }
        busy = true
        runHelper(["restore", archive.path, selected]) { data in
            do {
                let result = try JSONDecoder().decode(RestoreResult.self, from: data)
                message = "Wiederhergestellt: \(result.destination)"
                if let previous = result.previous { message += "\n\nVorheriger Stand gesichert: \(previous)" }
            } catch { message = "Das Ergebnis konnte nicht gelesen werden." }
            showMessage = true
        }
    }
    private func restoreAll() {
        guard let archive else { return }
        busy = true
        runHelper(["restore-all", archive.path]) { data in
            do {
                let result = try JSONDecoder().decode(RestoreAllResult.self, from: data)
                message = "\(result.count) Bestandteile wiederhergestellt."
                if !result.previous.isEmpty {
                    message += "\n\nVorherige Stände gesichert:\n" + result.previous.joined(separator: "\n")
                }
                message += "\n\nBitte Codex neu starten."
            } catch { message = "Das Ergebnis konnte nicht gelesen werden." }
            showMessage = true
        }
    }
    private func runHelper(_ arguments: [String], success: @escaping (Data) -> Void) {
        model.restoring = true
        let script = RestorePaths.bundledScript("codex-einzeln-wiederherstellen.py")
        DispatchQueue.global(qos: .userInitiated).async {
            let process = Process(); let pipe = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = ["python3", script.path] + arguments
            var env = ProcessInfo.processInfo.environment
            env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
            process.environment = env; process.standardOutput = pipe; process.standardError = pipe
            do {
                try process.run()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                DispatchQueue.main.async {
                    busy = false
                    model.restoring = false
                    if process.terminationStatus == 0 { success(data) }
                    else { message = String(decoding: data, as: UTF8.self); showMessage = true }
                }
            } catch {
                DispatchQueue.main.async { busy = false; model.restoring = false; message = error.localizedDescription; showMessage = true }
            }
        }
    }
}

private enum RestoreTarget: String, CaseIterable, Identifiable {
    case mail = "Apple Mail", photo = "PhotoCraft", word = "WordCraft", pixel = "Pixelmator Pro"
    var id: String { rawValue }
    var folder: String {
        switch self {
        case .mail: return "MCP.AppleMail"
        case .photo: return "MCP.PhotoCraft"
        case .word: return "MCP.WordCraft"
        case .pixel: return "MCP.PixelmatorPro"
        }
    }
    var script: String { self == .mail ? "MCP Wiederherstellen.command" : "Wiederherstellen.command" }
}

private struct SystemWindowBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        LinearGradient(
            colors: colorScheme == .dark
                ? [Color(red: 0.08, green: 0.13, blue: 0.23), Color(red: 0.04, green: 0.07, blue: 0.13)]
                : [Color(red: 0.93, green: 0.97, blue: 1.0), Color(red: 0.83, green: 0.91, blue: 0.97)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

private struct WindowGlassBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .underWindowBackground
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

private extension View {
    func ivoryContentAppearance(_ theme: BackupTheme) -> some View {
        self.transformEnvironment(\.colorScheme) { scheme in
            if theme == .ivory { scheme = .light }
        }
    }

    @ViewBuilder func themePanel(glass: Bool, dark: Bool, radius: CGFloat, palette: ThemePalette?) -> some View {
        if let palette {
            let shape = RoundedRectangle(cornerRadius: radius)
            self.background(palette.surface, in: shape)
                .overlay { shape.strokeBorder(palette.outline).allowsHitTesting(false) }
        } else if glass {
            if #available(macOS 26.0, *) {
                self.glassEffect(.regular, in: .rect(cornerRadius: radius))
            } else {
                self.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: radius))
            }
        } else {
            self.background(dark ? Color.white.opacity(0.07) : Color.white.opacity(0.72), in: RoundedRectangle(cornerRadius: radius))
        }
    }
    @ViewBuilder func themeIcon(palette: ThemePalette?) -> some View {
        if let palette {
            self.background(palette.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
        } else if #available(macOS 26.0, *) {
            self.glassEffect(.regular.tint(.cyan.opacity(0.16)), in: .rect(cornerRadius: 14))
        } else {
            self.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
        }
    }
    @ViewBuilder func backupButtonStyle(palette: ThemePalette?) -> some View {
        if let palette {
            self.buttonStyle(.borderedProminent).tint(palette.buttonTint)
        } else if #available(macOS 26.0, *) {
            self.buttonStyle(.glassProminent).tint(.cyan)
        } else {
            self.buttonStyle(.borderedProminent).tint(.cyan)
        }
    }

    @ViewBuilder func restoreButtonStyle(palette: ThemePalette?, glass: Bool) -> some View {
        if glass {
            self.backupButtonStyle(palette: nil)
        } else {
            self.buttonStyle(.borderedProminent).tint(palette?.buttonTint)
        }
    }

}

@main struct CodexRestoreApp: App {
    @State private var model = BackupModel()
    var body: some Scene {
        WindowGroup { ContentView().environment(model) }
            .windowResizability(.contentMinSize)
        Window("Codex wiederherstellen", id: "codex-restore") {
            CodexRestoreView().environment(model)
        }
        .defaultSize(width: 620, height: 500)
        .windowResizability(.contentMinSize)
    }
}
