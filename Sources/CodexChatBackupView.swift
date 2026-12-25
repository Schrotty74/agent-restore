import AppKit
import SwiftUI

struct CodexChatBackupView: View {
    private enum ChatList {
        case loading
        case loaded([AIChat])
        case failed(String)
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("backupTheme") private var theme = BackupTheme.system
    @AppStorage("localBackupFolder") private var localBackupFolder = ""
    @State private var provider = AIProvider.codex
    @State private var chatList = ChatList.loading
    @State private var refreshID = 0
    @State private var search = ""
    @State private var selection = Set<AIChat.ID>()
    @State private var includeMarkdown = false
    @State private var saving = false
    @State private var saveError: String?
    @State private var savedFolder: URL?

    private var palette: ThemePalette? { theme.palette(isDark: colorScheme == .dark) }

    private var allChats: [AIChat] {
        guard case let .loaded(chats) = chatList else { return [] }
        return chats
    }

    private var filteredChats: [AIChat] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return allChats }
        return allChats.filter {
            $0.title.localizedStandardContains(query)
                || $0.project.localizedStandardContains(query)
                || ($0.isArchived && "Archiviert".localizedStandardContains(query))
        }
    }

    var body: some View {
        let chats = filteredChats
        let selectedChats = chats.filter { selection.contains($0.id) }
        let active = allChats.filter { !$0.isArchived }
        let archived = allChats.filter(\.isArchived)
        VStack(spacing: 0) {
            VStack(spacing: 10) {
                Picker("KI-Anbieter", selection: $provider) {
                    ForEach(AIProvider.allCases) { item in
                        Text(item.shortName).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .tint(palette?.tint ?? Color(nsColor: .controlAccentColor))
                .labelsHidden()
                .onChange(of: provider) {
                    selection = []
                    savedFolder = nil
                    saveError = nil
                    refreshID += 1
                }

                HStack(spacing: 8) {
                    TextField("Titel oder Projekt suchen", text: $search)
                        .textFieldStyle(.roundedBorder)
                    Button {
                        selection = []
                        savedFolder = nil
                        saveError = nil
                        refreshID += 1
                    } label: {
                        Label("Chatliste aktualisieren", systemImage: "arrow.clockwise")
                            .labelStyle(.iconOnly)
                    }
                    .help("Chatliste aktualisieren")
                }
            }
            .padding(16)
            .disabled(saving)
            chatListContent(chats)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            VStack(alignment: .leading, spacing: 12) {
                if let saveError {
                    Text(saveError)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                } else if let savedFolder {
                    HStack {
                        Label("Sicherung erstellt", systemImage: "checkmark.circle")
                        Spacer()
                        Button("Im Finder zeigen") {
                            NSWorkspace.shared.activateFileViewerSelecting([savedFolder])
                        }
                    }
                }
                HStack(spacing: 8) {
                    Toggle("Markdown-Lesekopie mitsichern", isOn: $includeMarkdown)
                        .toggleStyle(.checkbox)
                        .disabled(saving)
                    Spacer()
                    if saving { ProgressView().controlSize(.small).accessibilityLabel("Sicherung läuft") }
                    Button("Schließen") { dismiss() }
                        .nativeRestoreGlass()
                        .keyboardShortcut(.cancelAction)
                        .disabled(saving)
                    Button(selectedChats.count > 1 ? "\(selectedChats.count) Chats sichern …" : "Sichern …") {
                        chooseDestination(for: selectedChats)
                    }
                    .keyboardShortcut(.defaultAction)
                    .help("Mehrere Chats mit ⌘-Klick oder ⇧-Klick auswählen")
                    .disabled(selectedChats.isEmpty || saving)
                }
                Menu("Sammelsicherung") {
                    if provider.supportsArchivedChats {
                        Button("Alle aktiven Chats sichern …") {
                            chooseDestination(for: active, group: .active)
                        }
                        .disabled(active.isEmpty)
                        Button("Alle archivierten Chats sichern …") {
                            chooseDestination(for: archived, group: .archived)
                        }
                        .disabled(archived.isEmpty)
                    } else {
                        Button("Alle Chats sichern …") {
                            chooseDestination(for: allChats, group: .all)
                        }
                        .disabled(allChats.isEmpty)
                    }
                }
                .disabled(saving || allChats.isEmpty)
            }
            .padding(16)
        }
        .frame(minWidth: 560, minHeight: 380)
        .backupWindowTheme(theme)
        .onChange(of: selection) {
            savedFolder = nil
            saveError = nil
        }
        .task(id: "\(provider.rawValue)-\(refreshID)") {
            let currentProvider = provider
            chatList = .loading
            do {
                let chats = try await Task.detached(priority: .userInitiated) {
                    try AIChatStore.list(provider: currentProvider)
                }.value
                if !Task.isCancelled { chatList = .loaded(chats) }
            } catch {
                if !Task.isCancelled { chatList = .failed(error.localizedDescription) }
            }
        }
    }

    @ViewBuilder
    private func chatListContent(_ chats: [AIChat]) -> some View {
        switch chatList {
        case .loading:
            ProgressView("Lokale \(provider.shortName)-Chats werden geladen …")
        case .failed(let reason):
            ContentUnavailableView("Chatliste konnte nicht geladen werden", systemImage: "exclamationmark.triangle",
                                   description: Text(reason))
        case .loaded(let allChats) where allChats.isEmpty:
            if provider == .claude {
                ContentUnavailableView("Keine lokalen Claude-Code-Chats gefunden", systemImage: "bubble.left",
                                       description: Text("Klassische Claude.ai-Chats liegen in der Cloud."))
            } else {
                ContentUnavailableView("Keine lokalen \(provider.shortName)-Chats gefunden", systemImage: "bubble.left")
            }
        case .loaded where chats.isEmpty:
            ContentUnavailableView("Keine passenden Chats", systemImage: "magnifyingglass")
        case .loaded:
            if provider.supportsArchivedChats {
                List(selection: $selection) {
                    chatSection("Aktive Chats", chats.filter { !$0.isArchived })
                    chatSection("Archivierte Chats", chats.filter(\.isArchived))
                }
                .listStyle(.inset)
                .alternatingRowBackgrounds(.disabled)
                .scrollContentBackground(.hidden)
                .themePanel(glass: false, dark: colorScheme == .dark, radius: 12, palette: palette)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .padding(.horizontal, 16)
                .disabled(saving)
            } else {
                List(selection: $selection) {
                    chatSection("Chats", chats)
                }
                .listStyle(.inset)
                .alternatingRowBackgrounds(.disabled)
                .scrollContentBackground(.hidden)
                .themePanel(glass: false, dark: colorScheme == .dark, radius: 12, palette: palette)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .padding(.horizontal, 16)
                .disabled(saving)
            }
        }
    }

    @ViewBuilder
    private func chatSection(_ title: LocalizedStringKey, _ chats: [AIChat]) -> some View {
        if !chats.isEmpty {
            Section(title) {
                ForEach(chats) { chat in
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(chat.title)
                                .lineLimit(1)
                                .help(chat.title)
                            if !chat.project.isEmpty {
                                Text(URL(fileURLWithPath: chat.project).lastPathComponent)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                    .help(chat.project)
                            }
                        }
                        Spacer(minLength: 8)
                        Text(chat.date, format: .dateTime.day().month().year().hour().minute())
                    }
                    .font(.callout)
                    .padding(.vertical, 4)
                    .tag(chat.id)
                }
            }
        }
    }

    private func chooseDestination(for chats: [AIChat], group: AIChatStore.BackupGroup? = nil) {
        guard !chats.isEmpty else { return }
        let panel = NSOpenPanel()
        panel.title = "Ordner für die Chat-Sicherung auswählen"
        panel.prompt = "Hier sichern"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        if localBackupFolder.hasPrefix("/"), FileManager.default.fileExists(atPath: localBackupFolder) {
            panel.directoryURL = URL(fileURLWithPath: localBackupFolder, isDirectory: true)
        }
        guard panel.runModal() == .OK, let destination = panel.url else { return }

        saving = true
        saveError = nil
        savedFolder = nil
        let writeMarkdown = includeMarkdown
        let currentProvider = provider
        Task {
            defer { saving = false }
            do {
                savedFolder = try await Task.detached(priority: .userInitiated) {
                    try AIChatStore.backup(
                        chats: chats,
                        provider: currentProvider,
                        to: destination,
                        includeMarkdown: writeMarkdown,
                        group: group
                    )
                }.value
            } catch {
                saveError = "Die Sicherung ist fehlgeschlagen. \(error.localizedDescription)"
            }
        }
    }
}

enum CodexChatBackup {
    enum Group: Sendable {
        case active
        case archived

        var folderName: String {
            switch self {
            case .active: "Aktive Codex-Chats"
            case .archived: "Archivierte Codex-Chats"
            }
        }
    }

    private struct BatchFailure: LocalizedError {
        let title: String
        let cause: Error

        var errorDescription: String? { "„\(title)“ konnte nicht gesichert werden. \(cause.localizedDescription)" }
    }

    static func saveBatch(_ chats: [CodexChat], group: Group, to destination: URL,
                          includeMarkdown: Bool) throws -> URL {
        try CodexChatStore.validateBackupDestination(destination)
        let files = FileManager.default
        let stage = destination.appendingPathComponent(".codex-chats-\(UUID().uuidString)", isDirectory: true)
        try files.createDirectory(at: stage, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? files.removeItem(at: stage) }
        for chat in chats {
            do {
                _ = try save(chat, to: stage, includeMarkdown: includeMarkdown)
            } catch {
                throw BatchFailure(title: chat.title, cause: error)
            }
        }
        let date = Date.now.formatted(.iso8601.year().month().day())
        let name = "\(group.folderName) – \(date) – \(UUID().uuidString.prefix(8))"
        let result = destination.appendingPathComponent(name, isDirectory: true)
        try files.moveItem(at: stage, to: result)
        return result
    }

    static func save(_ chat: CodexChat, to destination: URL, includeMarkdown: Bool) throws -> URL {
        let files = FileManager.default
        try CodexChatStore.validateBackupDestination(destination)
        let stage = destination.appendingPathComponent(".codex-chat-\(UUID().uuidString)", isDirectory: true)
        try files.createDirectory(at: stage, withIntermediateDirectories: false,
                                  attributes: [.posixPermissions: 0o700])
        defer { try? files.removeItem(at: stage) }

        let original = stage.appendingPathComponent(chat.sourceURL.lastPathComponent)
        try files.copyItem(at: chat.sourceURL, to: original)
        if includeMarkdown {
            let markdown = try CodexChatStore.markdown(for: chat, from: original)
            try markdown.write(to: stage.appendingPathComponent("Chat.md"), atomically: true, encoding: .utf8)
        } else {
            try CodexChatStore.verifyOriginal(for: chat, at: original)
        }

        var title = String(chat.title
            .components(separatedBy: CharacterSet.controlCharacters.union(CharacterSet(charactersIn: "/:")))
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines).prefix(44))
        while title.utf8.count > 120 { title.removeLast() }
        let name = title.isEmpty ? "Codex-Chat" : "Codex-Chat – \(title)"
        let preferred = destination.appendingPathComponent(name, isDirectory: true)
        let result = files.fileExists(atPath: preferred.path)
            ? destination.appendingPathComponent("\(name) – \(UUID().uuidString.prefix(8))", isDirectory: true)
            : preferred
        try files.moveItem(at: stage, to: result)
        return result
    }
}
