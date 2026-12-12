import Foundation

/// Supported subscription quota pools monitored by GQuota.
public enum PoolKind: String, Codable, CaseIterable, Sendable, Identifiable {
    case gemini
    case antigravity

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .gemini:
            return "Gemini"
        case .antigravity:
            return "Antigravity"
        }
    }
}
