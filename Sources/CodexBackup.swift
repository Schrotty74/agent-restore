import AppKit
import SwiftUI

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
    @AppStorage("backupIncludeCodex") private var includeCodex = false
    @AppStorage("backupIncludeAntigravity") private var includeAntigravity = false
    @AppStorage("backupIncludeClaude") private var includeClaude = false
    @AppStorage("backupIncludeMCPs") private var includeMCPs = false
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

    private func persistProviderPreferences() {
        let defaults = UserDefaults.standard
        defaults.set(includeCodex, forKey: "backupIncludeCodex")
        defaults.set(includeAntigravity, forKey: "backupIncludeAntigravity")
        defaults.set(includeClaude, forKey: "backupIncludeClaude")
        defaults.set(includeMCPs, forKey: "backupIncludeMCPs")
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
        // Without saved values the .command starter would pick the installed AIs itself.
        .onAppear { persistProviderPreferences() }
        .onChange(of: includeCodex) { persistProviderPreferences() }
        .onChange(of: includeAntigravity) { persistProviderPreferences() }
        .onChange(of: includeClaude) { persistProviderPreferences() }
        .onChange(of: includeMCPs) { persistProviderPreferences() }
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
                    ActionButton("Zweites Sicherungsziel entfernen", systemImage: "xmark.circle") {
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
                        Button(model.running && model.state == "Sicherung läuft" ? "Läuft …" : "Backup starten") {
                            if let local = RestorePaths.backupFolder(localBackupFolder) {
                                persistProviderPreferences()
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
                    LabeledContent("Sicherung prüfen") {
                        Button("Prüfen …") {
                            if let local = RestorePaths.backupFolder(localBackupFolder) { model.check(folder: local) }
                        }
                        .nativeRestoreGlass()
                        .help("Stellt die neuesten KI-Sicherungen probeweise in einen temporären Ordner wieder her")
                        .disabled(localBackupFolder.isEmpty)
                        .accessibilityLabel("Sicherung prüfen")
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
                InteractiveGlassButton(title: title, systemImage: icon,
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

@main struct CodexRestoreApp: App {
    @State private var model = BackupModel()
    var body: some Scene {
        WindowGroup { ContentView().environment(model) }
            .windowResizability(.contentSize)
        Window("KI-Sicherung wiederherstellen", id: "codex-restore") {
            CodexRestoreView().environment(model)
        }
        .defaultSize(width: 620, height: 640)
        .windowResizability(.contentSize)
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
