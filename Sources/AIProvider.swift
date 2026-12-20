import Foundation

enum AIProvider: String, CaseIterable, Identifiable, Codable, Sendable {
    case codex
    case antigravity
    case claude

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .codex: "Codex"
        case .antigravity: "Google Antigravity"
        case .claude: "Claude"
        }
    }

    var shortName: String {
        switch self {
        case .codex: "Codex"
        case .antigravity: "Antigravity"
        case .claude: "Claude"
        }
    }

    var iconName: String {
        switch self {
        case .codex: "chevron.left.forwardslash.chevron.right"
        case .antigravity: "sparkles"
        case .claude: "text.bubble"
        }
    }

    var supportsArchivedChats: Bool {
        switch self {
        case .codex, .antigravity: true
        case .claude: false
        }
    }

    var isInstalledLocally: Bool {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        switch self {
        case .codex:
            if let path = ProcessInfo.processInfo.environment["CODEX_HOME"], path.hasPrefix("/") {
                return fm.fileExists(atPath: path)
            }
            return fm.fileExists(atPath: home.appendingPathComponent(".codex").path)
        case .antigravity:
            return fm.fileExists(atPath: home.appendingPathComponent(".gemini/config").path)
                || fm.fileExists(atPath: home.appendingPathComponent(".gemini/antigravity").path)
        case .claude:
            return fm.fileExists(atPath: home.appendingPathComponent("Library/Application Support/Claude").path)
                || fm.fileExists(atPath: home.appendingPathComponent(".claude").path)
        }
    }
}
