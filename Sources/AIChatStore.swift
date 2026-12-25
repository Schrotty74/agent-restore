import Foundation

struct AIChat: Identifiable, Sendable {
    let id: String
    let provider: AIProvider
    let title: String
    let project: String
    let date: Date
    let isArchived: Bool
    let sourceURL: URL
    var codexChat: CodexChat? = nil
}

struct RestoredAIChat: Sendable {
    let id: String
    let provider: AIProvider
    let alreadyPresent: Bool
    let note: String?
}

enum AIChatStore {
    enum StoreError: LocalizedError {
        case helperFailed(String)
        case invalidSelection
        case emptySelection

        var errorDescription: String? {
            switch self {
            case .helperFailed(let message): message
            case .invalidSelection: "Wähle eine Chat-Sitzungsdatei oder einen gültigen Sicherungsordner."
            case .emptySelection: "Keine Chats zum Sichern ausgewählt."
            }
        }
    }

    enum BackupGroup: Sendable {
        case active
        case archived
        case all

        var folderPrefix: String {
            switch self {
            case .active: "Aktive Chats"
            case .archived: "Archivierte Chats"
            case .all: "Chats"
            }
        }
    }

    private struct HelperChatDTO: Decodable {
        let id: String
        let provider: String
        let title: String
        let project: String
        let date: String
        let isArchived: Bool
        let sourcePath: String
    }

    private struct HelperRestoreDTO: Decodable {
        let id: String
        let provider: String
        let alreadyPresent: Bool
        let note: String?
    }

    private static var helperScript: URL {
        Bundle.main.bundleURL
            .appendingPathComponent("Contents/Resources/Scripts", isDirectory: true)
            .appendingPathComponent("ai-chat-helper.py")
    }

    private static func parseDate(_ raw: String) -> Date {
        let fractional = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
        if let parsed = try? fractional.parse(raw) { return parsed }
        let plain = Date.ISO8601FormatStyle(includingFractionalSeconds: false)
        if let parsed = try? plain.parse(raw) { return parsed }
        return .distantPast
    }

    private static func runHelper(_ arguments: [String]) throws -> Data {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["python3", "-B", helperScript.path] + arguments
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        process.environment = env
        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        try process.run()
        var outData = Data()
        var errData = Data()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            outData = outPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        group.wait()
        process.waitUntilExit()
        guard process.terminationReason == .exit && process.terminationStatus == 0 else {
            let message = String(decoding: errData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            throw StoreError.helperFailed(message.isEmpty ? "Das Chat-Hilfsskript ist fehlgeschlagen." : message)
        }
        return outData
    }

    static func list(provider: AIProvider) throws -> [AIChat] {
        switch provider {
        case .codex:
            return try CodexChatStore.list().map { chat in
                AIChat(
                    id: chat.id,
                    provider: .codex,
                    title: chat.title,
                    project: chat.project,
                    date: chat.date,
                    isArchived: chat.isArchived,
                    sourceURL: chat.sourceURL,
                    codexChat: chat
                )
            }
        case .antigravity, .claude:
            let data = try runHelper(["list", provider.rawValue])
            let items = try JSONDecoder().decode([HelperChatDTO].self, from: data)
            return items.map { item in
                AIChat(
                    id: item.id,
                    provider: provider,
                    title: item.title,
                    project: item.project,
                    date: parseDate(item.date),
                    isArchived: item.isArchived,
                    sourceURL: URL(fileURLWithPath: item.sourcePath)
                )
            }
        }
    }

    static func backup(
        chats: [AIChat],
        provider: AIProvider,
        to destination: URL,
        includeMarkdown: Bool,
        group: BackupGroup? = nil
    ) throws -> URL {
        guard !chats.isEmpty else { throw StoreError.emptySelection }
        if provider == .codex {
            let codexChats = chats.compactMap(\.codexChat)
            guard codexChats.count == chats.count else { throw StoreError.invalidSelection }
            if let group {
                let mappedGroup: CodexChatBackup.Group = group == .archived ? .archived : .active
                return try CodexChatBackup.saveBatch(codexChats, group: mappedGroup, to: destination, includeMarkdown: includeMarkdown)
            }
            var saved = destination
            for (index, chat) in codexChats.enumerated() {
                do {
                    saved = try CodexChatBackup.save(chat, to: destination, includeMarkdown: includeMarkdown)
                } catch where codexChats.count > 1 {
                    throw StoreError.helperFailed("„\(chat.title)“ konnte nicht gesichert werden, "
                        + "\(index) von \(codexChats.count) Chats sind gesichert. \(error.localizedDescription)")
                }
            }
            return codexChats.count > 1 ? destination : saved
        }

        let targetRoot: URL
        if let group {
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd HH-mm-ss"
            let name = "\(provider.shortName) – \(group.folderPrefix) \(formatter.string(from: Date()))"
            targetRoot = destination.appendingPathComponent(name, isDirectory: true)
            try FileManager.default.createDirectory(at: targetRoot, withIntermediateDirectories: true)
        } else {
            targetRoot = destination
        }

        if chats.count > 1 {
            var args = ["backup-batch", provider.rawValue, targetRoot.path]
            if includeMarkdown { args.append("--markdown") }
            args.append("--")
            args.append(contentsOf: chats.map { provider == .antigravity ? $0.id : $0.sourceURL.path })
            _ = try runHelper(args)
        } else if let chat = chats.first {
            let reference = provider == .antigravity ? chat.id : chat.sourceURL.path
            var args = ["backup", provider.rawValue, reference, targetRoot.path]
            if includeMarkdown { args.append("--markdown") }
            _ = try runHelper(args)
        }
        return targetRoot
    }

    static func restore(from selection: URL) throws -> RestoredAIChat {
        let fm = FileManager.default
        let resources = try selection.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard resources.isSymbolicLink != true else { throw StoreError.invalidSelection }

        if resources.isDirectory == true {
            if fm.fileExists(atPath: selection.appendingPathComponent("antigravity-chat-backup.json").path) {
                return try restoreViaHelper(provider: .antigravity, source: selection)
            }
            if fm.fileExists(atPath: selection.appendingPathComponent("claude-chat-backup.json").path) {
                return try restoreViaHelper(provider: .claude, source: selection)
            }
            let result = try CodexChatStore.restore(from: selection)
            return RestoredAIChat(id: result.id, provider: .codex, alreadyPresent: result.alreadyPresent, note: nil)
        }

        let name = selection.lastPathComponent
        if name == "antigravity-chat-backup.json" {
            return try restoreViaHelper(provider: .antigravity, source: selection.deletingLastPathComponent())
        }
        if name == "claude-chat-backup.json" {
            return try restoreViaHelper(provider: .claude, source: selection.deletingLastPathComponent())
        }
        if name.hasPrefix("rollout-") && (name.hasSuffix(".jsonl") || name.hasSuffix(".jsonl.zst")) {
            let result = try CodexChatStore.restore(from: selection)
            return RestoredAIChat(id: result.id, provider: .codex, alreadyPresent: result.alreadyPresent, note: nil)
        }
        if name.hasSuffix(".jsonl") {
            return try restoreViaHelper(provider: .claude, source: selection)
        }
        throw StoreError.invalidSelection
    }

    private static func restoreViaHelper(provider: AIProvider, source: URL) throws -> RestoredAIChat {
        let data = try runHelper(["restore", provider.rawValue, source.path])
        let dto = try JSONDecoder().decode(HelperRestoreDTO.self, from: data)
        return RestoredAIChat(
            id: dto.id,
            provider: provider,
            alreadyPresent: dto.alreadyPresent,
            note: dto.note
        )
    }
}
