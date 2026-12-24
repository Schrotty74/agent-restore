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
        true
    }
}
