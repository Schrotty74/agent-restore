import Foundation

struct CodexChat: Identifiable, Sendable {
    let id: String
    let title: String
    let project: String
    let date: Date
    let isArchived: Bool
    let sourceURL: URL
}

enum CodexChatStore {
    enum StoreError: LocalizedError {
        case missingDirectory
        case invalidSession
        case noMessages
        case destinationInHistory
        case invalidBackupSelection

        var errorDescription: String? {
            switch self {
            case .missingDirectory: "Der lokale Codex-Verlauf wurde nicht gefunden."
            case .invalidSession: "Die Sitzungsdatei gehört nicht zur ausgewählten Unterhaltung oder ist beschädigt."
            case .noMessages: "Die Datei enthält keine lesbaren sichtbaren Nachrichten."
            case .destinationInHistory: "Wähle einen Zielordner außerhalb des Codex-Verlaufs."
            case .invalidBackupSelection: "Wähle eine Chat-Sitzungsdatei oder einen Sicherungsordner mit genau einer Sitzungsdatei."
            }
        }
    }

    private struct Message {
        let role: String
        let text: String
    }

    private static var home: URL {
        if let path = ProcessInfo.processInfo.environment["CODEX_HOME"], path.hasPrefix("/") {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex", isDirectory: true)
    }

    private static let historyDirectories = [("sessions", false), ("archived_sessions", true)]
    private static let injectedUserPrefixes = [
        "# AGENTS.md instructions", "<environment_context>", "<user_instructions>",
        "<system-reminder>", "<turn_aborted>", "<permissions instructions>",
        "<collaboration_mode>", "<skills_instructions>", "<developer"
    ]

    static func validateBackupDestination(_ destination: URL) throws {
        let path = destination.standardizedFileURL.resolvingSymlinksInPath().path
        for (directory, _) in historyDirectories {
            let history = home.appendingPathComponent(directory).standardizedFileURL.resolvingSymlinksInPath().path
            if path == history || path.hasPrefix(history + "/") { throw StoreError.destinationInHistory }
        }
    }

    // Read one JSON record at a time. A writer may leave the final line incomplete.
    private static func records(at url: URL, requireCompleteFile: Bool = false, scanLimit: Int = .max,
                                _ visit: ([String: Any]) throws -> Bool) throws {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let decoder = url.lastPathComponent.hasSuffix(".jsonl.zst") ? try CodexChatDecoder(file: file) : nil
        var pending = Data()
        func decode(_ line: Data) throws -> Bool {
            guard !line.isEmpty else { return true }
            guard let object = try? JSONSerialization.jsonObject(with: line),
                  let record = object as? [String: Any] else {
                if requireCompleteFile { throw StoreError.invalidSession }
                return true
            }
            return try visit(record)
        }
        var remaining = scanLimit
        while remaining > 0 {
            let size = min(65536, remaining)
            let chunk: Data?
            if let decoder {
                chunk = try decoder.read(upToCount: size)
            } else {
                chunk = try file.read(upToCount: size)
            }
            guard let chunk, !chunk.isEmpty else { break }
            remaining -= chunk.count
            var start = chunk.startIndex
            while let end = chunk[start...].firstIndex(of: 10) {
                pending.append(contentsOf: chunk[start..<end])
                if try !decode(pending) { return }
                pending.removeAll(keepingCapacity: true)
                start = chunk.index(after: end)
            }
            pending.append(contentsOf: chunk[start...])
        }
        if remaining > 0, !pending.isEmpty { _ = try decode(pending) }
    }

    private static func date(_ string: String?) -> Date? {
        guard let string else { return nil }
        let fractional = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
        if let result = try? fractional.parse(string) { return result }
        let plain = Date.ISO8601FormatStyle(includingFractionalSeconds: false)
        return try? plain.parse(string)
    }

    private static func message(_ record: [String: Any]) -> Message? {
        guard record["type"] as? String == "response_item",
              let payload = record["payload"] as? [String: Any],
              payload["type"] as? String == "message",
              let role = payload["role"] as? String, role == "user" || role == "assistant",
              let content = payload["content"] as? [[String: Any]] else { return nil }
        if let channel = payload["channel"] as? String, channel != "final" && channel != "commentary" { return nil }
        let parts = content.compactMap { part -> String? in
            guard let type = part["type"] as? String, ["input_text", "output_text", "text"].contains(type) else { return nil }
            guard let text = part["text"] as? String else { return nil }
            if role == "user", injectedUserPrefixes.contains(where: {
                text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix($0)
            }) { return nil }
            return text
        }
        let text = parts.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        return Message(role: role, text: text)
    }

    private static func metadata(at url: URL, titledIDs: Set<String>) throws -> (id: String, project: String, date: Date?, first: String)? {
        var id: String?
        var project = ""
        var timestamp: Date?
        var first = ""
        try records(at: url, scanLimit: 1024 * 1024) { record in
            if id == nil, record["type"] as? String == "session_meta",
               let payload = record["payload"] as? [String: Any] {
                if payload["thread_source"] as? String == "subagent"
                    || payload["source"] as? String == "subagent"
                    || (payload["source"] as? [String: Any])?["subagent"] != nil {
                    return false
                }
                id = payload["id"] as? String ?? payload["session_id"] as? String
                project = payload["cwd"] as? String ?? ""
                timestamp = date(payload["timestamp"] as? String ?? record["timestamp"] as? String)
                if let id, titledIDs.contains(id) { return false }
            } else if id != nil, let item = message(record), item.role == "user" {
                first = item.text
                return false
            }
            return true
        }
        guard let id, !id.isEmpty else { return nil }
        return (id, project, timestamp, first)
    }

    static func list() throws -> [CodexChat] {
        let fm = FileManager.default
        let root = home
        var titles: [String: (String, Date?)] = [:]
        let index = root.appendingPathComponent("session_index.jsonl")
        if fm.fileExists(atPath: index.path) {
            try records(at: index) { record in
                if let id = record["id"] as? String, let title = record["thread_name"] as? String {
                    let updated = date(record["updated_at"] as? String)
                    if titles[id] == nil || (updated ?? .distantPast) >= (titles[id]?.1 ?? .distantPast) {
                        titles[id] = (title, updated)
                    }
                }
                return true
            }
        }
        guard historyDirectories.contains(where: { fm.fileExists(atPath: root.appendingPathComponent($0.0).path) }) else {
            throw StoreError.missingDirectory
        }
        let titledIDs = Set(titles.keys.filter { !(titles[$0]?.0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) })
        var result: [CodexChat] = []
        for (name, archived) in historyDirectories {
            let directory = root.appendingPathComponent(name, isDirectory: true)
            guard fm.fileExists(atPath: directory.path) else { continue }
            var enumerationError: Error?
            let fileKeys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .contentModificationDateKey]
            guard let enumerator = fm.enumerator(at: directory, includingPropertiesForKeys: Array(fileKeys),
                                                  options: [.skipsHiddenFiles], errorHandler: { _, error in
                enumerationError = error
                return false
            }) else { throw StoreError.missingDirectory }
            for case let url as URL in enumerator {
                let filename = url.lastPathComponent
                guard filename.hasPrefix("rollout-"),
                      filename.hasSuffix(".jsonl") || filename.hasSuffix(".jsonl.zst") else { continue }
                let resources = try url.resourceValues(forKeys: fileKeys)
                guard resources.isRegularFile == true, resources.isSymbolicLink != true else { continue }
                let metadataResult: (id: String, project: String, date: Date?, first: String)?
                do {
                    metadataResult = try metadata(at: url, titledIDs: titledIDs)
                } catch StoreError.invalidSession {
                    continue
                }
                guard let meta = metadataResult else { continue }
                let indexed = titles[meta.id]
                let rawTitle = indexed?.0.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let fallback = meta.first.split(whereSeparator: \.isWhitespace).joined(separator: " ")
                let title = rawTitle.isEmpty ? (fallback.isEmpty ? "Chat ohne Titel" : String(fallback.prefix(90))) : rawTitle
                result.append(CodexChat(id: meta.id, title: title, project: meta.project,
                                        date: [resources.contentModificationDate, indexed?.1, meta.date].compactMap { $0 }.max() ?? .distantPast,
                                        isArchived: archived, sourceURL: url))
            }
            if let enumerationError { throw enumerationError }
        }
        var seen = Set<CodexChat.ID>()
        return result.sorted {
            if $0.date != $1.date { return $0.date > $1.date }
            if $0.isArchived != $1.isArchived { return !$0.isArchived }
            return $0.sourceURL.path < $1.sourceURL.path
        }.filter { seen.insert($0.id).inserted }
    }

    static func verifyOriginal(for chat: CodexChat, at url: URL) throws {
        let resources = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard resources.isRegularFile == true, resources.isSymbolicLink != true else { throw StoreError.invalidSession }
        var sessionID: String?
        try records(at: url, requireCompleteFile: true) { record in
            if sessionID == nil, record["type"] as? String == "session_meta",
               let payload = record["payload"] as? [String: Any] {
                sessionID = payload["id"] as? String ?? payload["session_id"] as? String
            }
            return true
        }
        guard sessionID == chat.id else { throw StoreError.invalidSession }
    }

    struct RestoredChat: Sendable {
        let id: String
        let alreadyPresent: Bool
    }

    private static func sessionExistsLocally(id: String) -> Bool {
        let fm = FileManager.default
        let root = home
        let targetID = id.lowercased()
        let suffixJSONL = "-\(targetID).jsonl"
        let suffixZST = "-\(targetID).jsonl.zst"
        for (name, _) in historyDirectories {
            let directory = root.appendingPathComponent(name, isDirectory: true)
            guard fm.fileExists(atPath: directory.path),
                  let enumerator = fm.enumerator(
                      at: directory,
                      includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
                      options: [.skipsHiddenFiles]
                  ) else { continue }
            for case let url as URL in enumerator {
                let filename = url.lastPathComponent.lowercased()
                guard filename.hasPrefix("rollout-"),
                      filename.hasSuffix(suffixJSONL) || filename.hasSuffix(suffixZST) else { continue }
                guard let resources = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
                      resources.isRegularFile == true, resources.isSymbolicLink != true else { continue }
                if let meta = try? metadata(at: url, titledIDs: [targetID]),
                   meta.id.lowercased() == targetID {
                    return true
                }
            }
        }
        return false
    }

    static func restore(from selection: URL) throws -> RestoredChat {
        let files = FileManager.default
        let resources = try selection.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard resources.isSymbolicLink != true else { throw StoreError.invalidBackupSelection }
        let source: URL
        if resources.isDirectory == true {
            let candidates = try files.contentsOfDirectory(at: selection, includingPropertiesForKeys: nil,
                                                           options: [.skipsHiddenFiles]).filter {
                let name = $0.lastPathComponent
                return name.hasPrefix("rollout-") && (name.hasSuffix(".jsonl") || name.hasSuffix(".jsonl.zst"))
            }
            guard candidates.count == 1, let original = candidates.first else { throw StoreError.invalidBackupSelection }
            source = original
        } else {
            source = selection
        }
        let sourceResources = try source.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard sourceResources.isRegularFile == true, sourceResources.isSymbolicLink != true else {
            throw StoreError.invalidBackupSelection
        }
        let name = source.lastPathComponent
        let pattern = #"^rollout-(\d{4})-(\d{2})-(\d{2})T\d{2}-\d{2}-\d{2}-([0-9A-Fa-f-]{36})\.jsonl(?:\.zst)?$"#
        let filename = name.hasSuffix(".zst") ? source.deletingPathExtension().lastPathComponent : name
        let regex = try NSRegularExpression(pattern: pattern)
        guard let match = regex.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)),
              let idRange = Range(match.range(at: 4), in: name),
              UUID(uuidString: String(name[idRange])) != nil else { throw StoreError.invalidBackupSelection }
        let id = String(name[idRange]).lowercased()
        guard let meta = try metadata(at: source, titledIDs: [id]), meta.id.lowercased() == id else {
            throw StoreError.invalidSession
        }
        let chat = CodexChat(id: meta.id, title: "", project: meta.project, date: meta.date ?? .distantPast,
                             isArchived: false, sourceURL: source)
        if sessionExistsLocally(id: id) {
            return RestoredChat(id: id, alreadyPresent: true)
        }

        var directory = home.appendingPathComponent("sessions", isDirectory: true)
        for component in 1...3 {
            guard let range = Range(match.range(at: component), in: name) else { throw StoreError.invalidSession }
            directory.appendPathComponent(String(name[range]), isDirectory: true)
        }
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        let stage = directory.appendingPathComponent(".restore-\(UUID().uuidString)", isDirectory: true)
        try files.createDirectory(at: stage, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? files.removeItem(at: stage) }
        let staged = stage.appendingPathComponent(filename)
        if name.hasSuffix(".zst") {
            try unpackChat(source, to: staged)
        } else {
            try files.copyItem(at: source, to: staged)
        }
        try verifyOriginal(for: chat, at: staged)
        try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: staged.path)
        let destination = directory.appendingPathComponent(filename)
        // Linking on the same volume creates the final path atomically and fails if it exists.
        try files.linkItem(at: staged, to: destination)
        return RestoredChat(id: id, alreadyPresent: false)
    }

    private static func unpackChat(_ source: URL, to destination: URL) throws {
        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        let decoder = try CodexChatDecoder(file: input)
        try Data().write(to: destination, options: .withoutOverwriting)
        let output = try FileHandle(forWritingTo: destination)
        defer { try? output.close() }
        while let chunk = try decoder.read(upToCount: 65536) {
            try output.write(contentsOf: chunk)
        }
        try output.close()
        if let modDate = try? source.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate {
            try? FileManager.default.setAttributes([.modificationDate: modDate], ofItemAtPath: destination.path)
        }
    }

    static func markdown(for chat: CodexChat, from url: URL? = nil) throws -> String {
        let source = url ?? chat.sourceURL
        try verifyOriginal(for: chat, at: source)
        var sections: [String] = []
        try records(at: source) { record in
            if let item = message(record) {
                sections.append("## \(item.role == "user" ? "Nutzer" : "Codex")\n\n\(item.text)")
            }
            return true
        }
        guard !sections.isEmpty else { throw StoreError.noMessages }
        let title = chat.title.replacingOccurrences(of: "\n", with: " ")
        return "# \(title)\n\n" + sections.joined(separator: "\n\n") + "\n"
    }
}
