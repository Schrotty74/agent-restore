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
    var detail = "KI-Assistenten und MCPs sichern."
    var output = ""
    var success: Bool? = nil

    func start(local: URL, second: URL?, providers: [AIProvider], includeMCPs: Bool) {
        guard !running else { return }
        running = true
        state = "Sicherung läuft"
        detail = "Sicherung wird vorbereitet …"
        output = ""
        success = nil
        let script = RestorePaths.bundledScript("alle-codex-mcp-backups.py")
        let providerList = providers.map(\.rawValue).joined(separator: ",")
        DispatchQueue.global(qos: .userInitiated).async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = ["python3", "-u", script.path]
            var env = ProcessInfo.processInfo.environment
            env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
            env["CODEX_RESTORE_LOCAL"] = local.path
            env["CODEX_RESTORE_CLOUD"] = second?.path
            env["CODEX_RESTORE_PROVIDERS"] = providerList
            env["CODEX_RESTORE_INCLUDE_MCPS"] = includeMCPs ? "1" : "0"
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
    private enum DashboardSection {
        case backups
        case chats
    }

    @State private var section = DashboardSection.backups
    @Environment(BackupModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @State private var restoreTarget: RestoreTarget?
    @State private var confirmRestore = false
    @State private var showMCPActions = false
    @State private var restoreError = false
    @AppStorage("backupTheme") private var theme = BackupTheme.system
    @AppStorage("localBackupFolder") private var localBackupFolder = ""
    @AppStorage("secondBackupFolder") private var secondBackupFolder = ""
    @AppStorage("backupIncludeCodex") private var includeCodex = AIProvider.codex.isInstalledLocally
    @AppStorage("backupIncludeAntigravity") private var includeAntigravity = AIProvider.antigravity.isInstalledLocally
    @AppStorage("backupIncludeClaude") private var includeClaude = AIProvider.claude.isInstalledLocally
    @AppStorage("backupIncludeMCPs") private var includeMCPs = true
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    private var selectedProviders: [AIProvider] {
        var list: [AIProvider] = []
        if includeCodex { list.append(.codex) }
        if includeAntigravity { list.append(.antigravity) }
        if includeClaude { list.append(.claude) }
        return list
    }
    private var usesGlassSurfaces: Bool { theme == .glass && !reduceTransparency }
    private var isDark: Bool { colorScheme == .dark }
    private var palette: ThemePalette? { theme.palette(isDark: isDark) }
    private var ink: Color { palette?.ink ?? (isDark ? .white : Color(red: 0.08, green: 0.12, blue: 0.19)) }
    private var accent: Color { palette?.tint ?? .cyan }
    private func secondaryInk(_ opacity: Double) -> Color {
        ink.opacity(palette == nil ? opacity : 0.85)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 14) {
                Image(systemName: "externaldrive.badge.checkmark")
                    .font(.system(size: 27, weight: .medium)).foregroundStyle(accent)
                    .frame(width: 56, height: 56)
                    .themeIcon(palette: palette, solid: reduceTransparency)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Agent Restore").font(.system(size: 25, weight: .bold))
                    Text("Sicherung für KI-Assistenten und MCPs").font(.subheadline).foregroundStyle(secondaryInk(0.65))
                }
                Spacer(minLength: 8)
                HStack {
                    Text("Darstellung")
                    ActionMenu(title: theme.label, accessibilityLabel: "Darstellung",
                               entries: BackupTheme.allCases.map { option in
                        ActionMenuEntry(title: option.label, selected: option == theme) { theme = option }
                    })
                }
            }
            backupSetup
            Picker("Bereich", selection: $section) {
                Text("KI & MCPs").tag(DashboardSection.backups)
                Text("Chats").tag(DashboardSection.chats)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            switch section {
            case .backups:
                backupSection
            case .chats:
                chatSection
            }
        }
        .padding(28)
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: 560)
        .background {
            if let palette {
                palette.background.ignoresSafeArea()
            } else if usesGlassSurfaces {
                WindowGlassBackground().ignoresSafeArea()
            } else {
                SystemWindowBackground().ignoresSafeArea()
            }
        }
        .foregroundStyle(ink)
        .ivoryContentAppearance(theme)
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

    @ViewBuilder
    private var backupSetup: some View {
        HStack(spacing: 12) {
            destination("Lokale Sicherung", icon: "externaldrive", path: $localBackupFolder)
            HStack(spacing: 6) {
                destination("Zweite Sicherung", icon: "folder", path: $secondBackupFolder, optional: true)
                if !secondBackupFolder.isEmpty {
                    ActionButton("Zweites Sicherungsziel entfernen", systemImage: "xmark.circle", iconOnly: true) {
                        secondBackupFolder = ""
                    }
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
        .themePanel(glass: usesGlassSurfaces, dark: isDark, radius: 16, palette: palette)
    }

    private var backupSection: some View {
        VStack(alignment: .leading, spacing: 22) {
            if !model.output.isEmpty {
                ScrollView {
                    Text(model.output).font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                        .foregroundStyle(secondaryInk(0.68)).frame(maxWidth: .infinity, alignment: .leading)
                }.frame(height: 100).padding(12)
                    .themePanel(glass: usesGlassSurfaces, dark: isDark, radius: 12, palette: palette)
            }
            actionPanel {
                LabeledContent("KI-Wiederherstellung") {
                    Button("Öffnen …") { openWindow(id: "codex-restore") }
                        .nativeRestoreGlass()
                        .accessibilityLabel("KI-Sicherung wiederherstellen")
                }
                .labeledContentStyle(DashboardActionStyle())
                Divider()
                LabeledContent("MCP-Wiederherstellung") {
                    Button("Öffnen …") { showMCPActions = true }
                        .nativeRestoreGlass()
                        .accessibilityLabel("MCP-Wiederherstellung öffnen")
                        .popover(isPresented: $showMCPActions) {
                            VStack(alignment: .leading, spacing: 8) {
                                ForEach(RestoreTarget.allCases) { target in
                                    Button(target.rawValue) {
                                        showMCPActions = false
                                        restoreTarget = target
                                        confirmRestore = true
                                    }
                                }
                                Divider()
                                Button("MCP-Server-Ort ändern …") {
                                    showMCPActions = false
                                    openServerLocation()
                                }
                            }
                            .padding(16)
                        }
                }
                .labeledContentStyle(DashboardActionStyle())
                Divider()
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 16) {
                        Toggle("Codex", isOn: $includeCodex)
                        Toggle("Antigravity", isOn: $includeAntigravity)
                        Toggle("Claude", isOn: $includeClaude)
                        Toggle("MCPs", isOn: $includeMCPs)
                        Spacer(minLength: 0)
                    }
                    .toggleStyle(.checkbox)
                    .font(.callout)
                    LabeledContent("Sicherung erstellen") {
                        Button(model.running ? "Läuft …" : "Backup starten") {
                            if let local = RestorePaths.backupFolder(localBackupFolder) {
                                model.start(
                                    local: local,
                                    second: RestorePaths.backupFolder(secondBackupFolder),
                                    providers: selectedProviders,
                                    includeMCPs: includeMCPs
                                )
                            }
                        }
                        .nativeRestoreGlass()
                        .disabled(localBackupFolder.isEmpty || (selectedProviders.isEmpty && !includeMCPs))
                    }
                    .labeledContentStyle(DashboardActionStyle())
                }
            }
        }
    }

    private var chatSection: some View {
        actionPanel {
            LabeledContent("Lokale KI-Chats sichern") {
                Button("Chats sichern …") { openWindow(id: "codex-chat-backup") }
                    .nativeRestoreGlass()
            }
            .labeledContentStyle(DashboardActionStyle())
            Divider()
            LabeledContent("Einzelnen KI-Chat wiederherstellen") {
                Button("Chat wiederherstellen …") { openWindow(id: "codex-chat-restore") }
                    .nativeRestoreGlass()
            }
            .labeledContentStyle(DashboardActionStyle())
        }
    }

    private func actionPanel<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 8, content: content)
            .padding(12)
            .themePanel(glass: false, dark: isDark, radius: 12, palette: palette)
            .disabled(model.running || model.restoreWindowOpen || model.restoring)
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

    @ViewBuilder
    private func destination(_ title: String, icon: String, path: Binding<String>, optional: Bool = false) -> some View {
        let detail = RestorePaths.backupFolder(path.wrappedValue)?.lastPathComponent
            ?? (optional ? "Optional · Ordner auswählen …" : "Ordner auswählen …")
        let label = HStack(spacing: 9) {
            Image(systemName: icon).foregroundStyle(accent).frame(width: 32, height: 32)
                .themeIcon(palette: palette, solid: reduceTransparency || usesGlassSurfaces)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.callout.weight(.medium))
                Text(detail).font(.caption).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            Image(systemName: "chevron.up.chevron.down").font(.caption)
        }
        .padding(14)
        let choose = {
            let panel = NSOpenPanel()
            panel.title = title + " auswählen"
            panel.canChooseFiles = false
            panel.canChooseDirectories = true
            panel.directoryURL = RestorePaths.backupFolder(path.wrappedValue)
            if panel.runModal() == .OK, let selection = panel.url,
               let folder = RestorePaths.backupFolder(selection.path) {
                path.wrappedValue = folder.path
            }
        }
        Group {
            if #available(macOS 27.0, *), !reduceTransparency {
                InteractiveGlassButton(title: title, systemImage: icon, prominent: false,
                                       tint: palette?.tint, detail: detail,
                                       folderLabel: AnyView(label.foregroundStyle(ink).accessibilityHidden(true)),
                                       action: choose)
                    .frame(maxWidth: .infinity)
            } else {
                Button(action: choose) {
                    label.themePanel(glass: usesGlassSurfaces, dark: isDark, radius: 12, palette: palette)
                }
                .buttonStyle(.plain)
            }
        }
        .help(RestorePaths.backupFolder(path.wrappedValue)?.path ?? (title + " auswählen"))
        .disabled(model.running || model.restoreWindowOpen || model.restoring)
    }
}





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
}
private struct RestoreAllResult: Decodable {
    let count: Int
    let previous: [String]
    let monitorMessage: String?
}

private enum RestoreScope: CaseIterable, Identifiable {
    case openArchive, selection, archive
    var id: Self { self }
}

private struct CodexRestoreView: View {
    private static let monitorID = "Applications/Codex Monitor.app"
    @Environment(\.dismiss) private var dismiss
    @Environment(BackupModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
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
    private var usesGlassSurfaces: Bool { theme == .glass && !reduceTransparency }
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
                }
            }
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

            HStack {
                Text("Vorhandene Dateien werden vor dem Ersetzen gesichert.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Schließen") { dismiss() }
                    .nativeRestoreGlass()
                    .disabled(busy)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
        }
        .frame(minWidth: 540, minHeight: 500)
        .foregroundStyle(palette?.ink ?? .primary)
        .tint(palette?.tint)
        .ivoryContentAppearance(theme)
        .background {
            if let palette {
                palette.background.ignoresSafeArea()
            } else if usesGlassSurfaces {
                WindowGlassBackground().ignoresSafeArea()
            } else {
                SystemWindowBackground().ignoresSafeArea()
            }
        }
        .onAppear { model.restoreWindowOpen = true }
        .onDisappear { model.restoreWindowOpen = false }
        .alert(showingMonitor ? "Codex Monitor wiederherstellen?" : "Bestandteil wiederherstellen?", isPresented: $confirm) {
            Button("Abbrechen", role: .cancel) {}
            Button("Wiederherstellen") { restore() }
        } message: {
            if showingMonitor {
                Text("Codex Monitor wird installiert und bei macOS als Hintergrunddienst angemeldet. Eine vorhandene Monitor-App wird vorher gesichert.")
            } else {
                Text("\(itemName) wird aus dem ausgewählten Backup wiederhergestellt. Ein vorhandenes Ziel wird vorher gesichert. \(archiveProviderName) danach bei Bedarf neu starten.")
            }
        }
        .alert("Gesamte \(archiveProviderName)-Sicherung wiederherstellen?", isPresented: $confirmAll) {
            Button("Abbrechen", role: .cancel) {}
            Button("Alles wiederherstellen") { restoreAll() }
        } message: {
            Text("Skills, Plugins, Einstellungen und die übrigen enthaltenen \(archiveProviderName)-Dateien werden ersetzt. Vorhandene Stände werden vorher gesichert. Starte \(archiveProviderName) danach neu."
                 + (archiveHasMonitor && includeMonitor ? " Codex Monitor wird ebenfalls installiert und angemeldet." : ""))
        }
        .alert("Wiederherstellung", isPresented: $showMessage) {
            Button("OK", role: .cancel) {}
        } message: { Text(message) }
    }
    private var restoreItemList: some View {
        let visibleItems = filteredItems
        let rowHeight: CGFloat = 28
        let listHeight = CGFloat(min(visibleItems.count, 10)) * rowHeight + 16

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
        .frame(idealHeight: listHeight, maxHeight: listHeight)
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
            case .selection: confirm = true
            case .archive:
                if items.isEmpty { chooseArchive() } else { confirmAll = true }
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
            }
            catch { message = "Die Liste konnte nicht gelesen werden."; showMessage = true }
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
            } catch { message = "Das Ergebnis konnte nicht gelesen werden." }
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

private struct DashboardActionStyle: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 12) {
            configuration.label
                .frame(maxWidth: .infinity, alignment: .leading)
            configuration.content
                .fixedSize(horizontal: true, vertical: false)
        }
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
    @ViewBuilder func themeIcon(palette: ThemePalette?, solid: Bool) -> some View {
        if let palette {
            self.background(palette.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
        } else if solid {
            self.background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
        } else if #available(macOS 26.0, *) {
            self.glassEffect(.regular.tint(.cyan.opacity(0.16)), in: .rect(cornerRadius: 14))
        } else {
            self.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
        }
    }
}

private struct NativeRestoreGlass: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if reduceTransparency {
            content.buttonStyle(.bordered).buttonBorderShape(.capsule)
        } else if #available(macOS 27.0, *), !reduceMotion {
            content.buttonStyle(.glass(.regular.interactive()))
        } else if #available(macOS 26.0, *) {
            content.buttonStyle(.glass)
        } else {
            content.buttonStyle(.bordered)
        }
    }
}

private extension View {
    func nativeRestoreGlass() -> some View { modifier(NativeRestoreGlass()) }
}

private struct ActionButton: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let title: String
    let systemImage: String?
    let prominent: Bool
    let tint: Color?
    let iconOnly: Bool
    let toolbarSize: Bool
    let action: () -> Void

    init(_ title: String, systemImage: String? = nil, prominent: Bool = false,
         tint: Color? = nil, iconOnly: Bool = false, toolbarSize: Bool = false,
         action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.prominent = prominent
        self.tint = tint
        self.iconOnly = iconOnly
        self.toolbarSize = toolbarSize
        self.action = action
    }

    @ViewBuilder private var label: some View {
        if iconOnly, let systemImage {
            Label(title, systemImage: systemImage).labelStyle(.iconOnly)
        } else if let systemImage {
            Label(title, systemImage: systemImage)
        } else {
            Text(title)
        }
    }

    private var standardButton: some View {
        Button(action: action) {
            label
                .fontWeight(prominent ? .semibold : .regular)
                .frame(maxWidth: toolbarSize ? .infinity : nil)
                .frame(minHeight: toolbarSize ? 24 : (prominent && systemImage != nil ? 24 : nil))
        }
    }

    var body: some View {
        if reduceTransparency {
            if iconOnly {
                standardButton.buttonStyle(.borderless)
            } else if #available(macOS 27.0, *), prominent {
                standardButton.buttonStyle(OpaqueCapsuleButtonStyle())
            } else if prominent {
                standardButton.buttonStyle(.borderedProminent)
            } else {
                standardButton.buttonStyle(.bordered)
            }
        } else if #available(macOS 27.0, *) {
            InteractiveGlassButton(title: title, systemImage: systemImage,
                                   prominent: prominent, tint: tint, iconOnly: iconOnly,
                                   toolbarSize: toolbarSize, action: action)
        } else if #available(macOS 26.0, *) {
            if prominent {
                standardButton.buttonStyle(.glassProminent).buttonBorderShape(.capsule).tint(tint)
            } else {
                standardButton.buttonStyle(.glass).buttonBorderShape(.capsule)
            }
        } else if prominent {
            standardButton.buttonStyle(.borderedProminent).tint(tint)
        } else {
            standardButton.buttonStyle(.bordered)
        }
    }
}

private struct ActionMenuEntry {
    let title: String
    var selected = false
    var separatorBefore = false
    let action: () -> Void
}

private struct ActionMenu: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let title: String
    var accessibilityLabel: String? = nil
    var systemImage: String? = nil
    var toolbarSize = false
    let entries: [ActionMenuEntry]

    var body: some View {
        if #available(macOS 27.0, *), !reduceTransparency {
            InteractiveGlassButton(title: title, systemImage: systemImage, prominent: false, tint: nil,
                                   toolbarSize: toolbarSize, accessibilityTitle: accessibilityLabel,
                                   menuEntries: entries, action: {})
        } else {
            Menu {
                ForEach(entries.indices, id: \.self) { index in
                    let entry = entries[index]
                    if entry.separatorBefore { Divider() }
                    Button(action: entry.action) {
                        if entry.selected {
                            Label(entry.title, systemImage: "checkmark")
                        } else {
                            Text(entry.title)
                        }
                    }
                }
            } label: {
                Group {
                    if let systemImage { Label(title, systemImage: systemImage) } else { Text(title) }
                }
                .frame(maxWidth: toolbarSize ? .infinity : nil)
                .frame(minHeight: toolbarSize ? 24 : nil)
            }
            .menuStyle(.button)
            .accessibilityLabel(accessibilityLabel ?? title)
        }
    }
}

@available(macOS 27.0, *)
private struct InteractiveGlassButton: NSViewRepresentable {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled
    let title: String
    let systemImage: String?
    let prominent: Bool
    let tint: Color?
    var iconOnly = false
    var toolbarSize = false
    var detail: String? = nil
    var folderLabel: AnyView? = nil
    var accessibilityTitle: String? = nil
    var menuEntries: [ActionMenuEntry] = []
    let action: () -> Void

    final class Coordinator: NSObject {
        var action: () -> Void
        var entries: [ActionMenuEntry] = []
        init(action: @escaping () -> Void) { self.action = action }
        @objc func activate(_ button: NSButton) {
            if entries.isEmpty {
                action()
            } else {
                presentMenu(from: button)
            }
        }
        func presentMenu(from view: NSView) {
            let menu = NSMenu()
            for (index, entry) in entries.enumerated() {
                if entry.separatorBefore { menu.addItem(.separator()) }
                let item = NSMenuItem(title: entry.title, action: #selector(selectEntry(_:)), keyEquivalent: "")
                item.target = self
                item.tag = index
                item.state = entry.selected ? .on : .off
                menu.addItem(item)
            }
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: view.bounds.minY), in: view)
        }
        @objc private func selectEntry(_ item: NSMenuItem) {
            guard entries.indices.contains(item.tag) else { return }
            entries[item.tag].action()
        }
    }

    final class FolderLabelView: NSHostingView<AnyView> {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    final class GlassView: NSGlassEffectView {
        let buttonContainer = NSView()
        let button = NSButton()
        var folderLabelView: FolderLabelView?

        override func layout() {
            super.layout()
            if cornerRadius != bounds.height / 2 { cornerRadius = bounds.height / 2 }
            if contentView === buttonContainer {
                buttonContainer.frame = buttonContainer.superview?.bounds ?? bounds
                button.frame = buttonContainer.bounds
                folderLabelView?.frame = buttonContainer.bounds
            } else {
                button.frame = button.superview?.bounds ?? bounds
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(action: action) }

    func makeNSView(context: Context) -> GlassView {
        let view = GlassView()
        view.button.setButtonType(.momentaryPushIn)
        view.button.isBordered = false
        view.button.imagePosition = .imageLeading
        view.button.imageHugsTitle = true
        view.button.lineBreakMode = .byTruncatingTail
        view.button.target = context.coordinator
        view.button.action = #selector(Coordinator.activate(_:))
        if folderLabel != nil || iconOnly {
            view.buttonContainer.addSubview(view.button)
            if let folderLabel {
                let labelView = FolderLabelView(rootView: folderLabel)
                view.buttonContainer.addSubview(labelView)
                view.folderLabelView = labelView
            }
            view.contentView = view.buttonContainer
        } else {
            view.contentView = view.button
        }
        return view
    }

    func updateNSView(_ view: GlassView, context: Context) {
        context.coordinator.action = action
        context.coordinator.entries = menuEntries
        let label = accessibilityTitle ?? title
        let font = NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: prominent ? .semibold : .regular)
        view.button.font = font
        view.button.imagePosition = iconOnly ? .imageOnly : .imageLeading
        view.button.setAccessibilityLabel(label)
        view.button.setAccessibilityValue(detail ?? (accessibilityTitle == nil ? nil : title))
        if let folderLabel {
            view.folderLabelView?.rootView = AnyView(folderLabel.opacity(isEnabled ? 1 : 0.42))
            view.button.title = ""
        } else if iconOnly {
            view.button.title = ""
        } else {
            view.button.title = menuEntries.isEmpty ? title : title + "  ⌄"
        }
        view.button.image = folderLabel == nil
            ? systemImage.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }
            : nil
        view.button.isEnabled = isEnabled
        view.tintColor = tint.map { NSColor($0).withAlphaComponent(0.38) }
        view.effectIsInteractive = isEnabled && !reduceMotion
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: GlassView, context: Context) -> CGSize? {
        let size = nsView.button.intrinsicContentSize
        if toolbarSize {
            return CGSize(width: 212, height: 24)
        }
        if let label = nsView.folderLabelView {
            return CGSize(width: proposal.width.flatMap { $0.isFinite ? max(0, $0) : nil } ?? label.fittingSize.width,
                          height: 60)
        }
        if iconOnly {
            let side = max(34, size.width, size.height)
            return CGSize(width: side, height: side)
        }
        return CGSize(width: size.width + (systemImage == nil ? 24 : 36),
                      height: max(size.height, systemImage == nil ? 24 : 32))
    }
}

private struct OpaqueCapsuleButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .fontWeight(.semibold)
            .foregroundStyle(Color(nsColor: .labelColor).opacity(isEnabled ? 1 : 0.42))
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .background {
                Capsule()
                    .fill(Color(nsColor: .controlColor))
                    .overlay {
                        Capsule().fill(Color(nsColor: .labelColor).opacity(configuration.isPressed ? 0.16 : 0.08))
                    }
            }
            .contentShape(.capsule)
    }
}

@main struct CodexRestoreApp: App {
    @State private var model = BackupModel()
    var body: some Scene {
        WindowGroup { ContentView().environment(model) }
            .windowResizability(.contentSize)
        Window("KI-Sicherung wiederherstellen", id: "codex-restore") {
            CodexRestoreView().environment(model)
        }
        .defaultSize(width: 620, height: 500)
        .windowResizability(.contentMinSize)
        Window("KI-Chats sichern", id: "codex-chat-backup") {
            CodexChatBackupView()
        }
        .defaultSize(width: 640, height: 460)
        .windowResizability(.contentMinSize)
        Window("KI-Chat wiederherstellen", id: "codex-chat-restore") {
            CodexChatRestoreView()
        }
        .windowResizability(.contentSize)
    }
}
