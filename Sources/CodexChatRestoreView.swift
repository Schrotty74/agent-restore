import AppKit
import SwiftUI

struct CodexChatRestoreView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("localBackupFolder") private var localBackupFolder = ""
    @State private var restoring = false
    @State private var restored: CodexChatStore.RestoredChat?
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Wähle den Sicherungsordner eines einzelnen Chats oder seine Sitzungsdatei.")
            if let restored {
                Label(restored.alreadyPresent ? "Der Chat ist bereits vorhanden." : "Der Chat wurde wiederhergestellt.",
                      systemImage: "checkmark.circle")
            }
            if let error {
                Text(error)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            HStack {
                if restoring {
                    ProgressView().controlSize(.small).accessibilityLabel("Chat wird wiederhergestellt")
                }
                Spacer()
                Button("Schließen") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .disabled(restoring)
                if let restored {
                    Button("In Codex öffnen") { openInCodex(restored) }
                }
                Button("Sicherung auswählen …", action: selectBackup)
                    .keyboardShortcut(.defaultAction)
                    .disabled(restoring)
            }
        }
        .padding(20)
        .frame(minWidth: 470)
    }

    private func selectBackup() {
        let panel = NSOpenPanel()
        panel.title = "Codex-Chat zur Wiederherstellung auswählen"
        panel.prompt = "Wiederherstellen"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        if localBackupFolder.hasPrefix("/"), FileManager.default.fileExists(atPath: localBackupFolder) {
            panel.directoryURL = URL(fileURLWithPath: localBackupFolder, isDirectory: true)
        }
        guard panel.runModal() == .OK, let source = panel.url else { return }
        restoring = true
        error = nil
        restored = nil
        Task {
            defer { restoring = false }
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    try CodexChatStore.restore(from: source)
                }.value
                restored = result
                openInCodex(result)
            } catch {
                self.error = "Der Chat konnte nicht wiederhergestellt werden. \(error.localizedDescription)"
            }
        }
    }

    private func openInCodex(_ chat: CodexChatStore.RestoredChat) {
        error = nil
        guard let link = URL(string: "codex://threads/\(chat.id)"), NSWorkspace.shared.open(link) else {
            error = "Der Link zum Chat konnte nicht in Codex geöffnet werden."
            return
        }
    }
}
