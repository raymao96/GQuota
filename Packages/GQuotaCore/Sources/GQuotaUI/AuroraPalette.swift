import SwiftUI
import GQuotaCore

/// Light (ceramic frosted) and Dark (obsidian frosted) design tokens for GQuota.
public enum AuroraPalette {
    public static func resolvedScheme(preference: ThemePreference, system: ColorScheme) -> ColorScheme {
        switch preference {
        case .system:
            return system
        case .light:
            return .light
        case .dark:
            return .dark
        }
    }

    // MARK: - Surfaces

    public static func containerBackground(for scheme: ColorScheme) -> LinearGradient {
        switch scheme {
        case .light:
            return LinearGradient(
                colors: [
                    Color(red: 0.961, green: 0.961, blue: 0.969), // #F5F5F7 neutral macOS light
                    Color(red: 0.945, green: 0.945, blue: 0.953)  // #F1F1F3
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .dark:
            return LinearGradient(
                colors: [
                    Color(red: 0.118, green: 0.118, blue: 0.125), // #1E1E20 neutral macOS graphite
                    Color(red: 0.098, green: 0.098, blue: 0.106)  // #19191B
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        @unknown default:
            return containerBackground(for: .light)
        }
    }

    public static func cardFill(for scheme: ColorScheme) -> Color {
        switch scheme {
        case .light:
            return Color.white.opacity(0.92)
        case .dark:
            return Color(red: 0.149, green: 0.149, blue: 0.157).opacity(0.94) // #262628 neutral graphite
        @unknown default:
            return Color.white.opacity(0.92)
        }
    }

    public static func cardBorder(for scheme: ColorScheme) -> Color {
        switch scheme {
        case .light:
            return Color.black.opacity(0.065)
        case .dark:
            return Color.white.opacity(0.085)
        @unknown default:
            return Color.black.opacity(0.065)
        }
    }

    public static func trackFill(for scheme: ColorScheme) -> Color {
        switch scheme {
        case .light:
            return Color.black.opacity(0.075)
        case .dark:
            return Color.white.opacity(0.10)
        @unknown default:
            return Color.gray.opacity(0.25)
        }
    }

    public static func primaryText(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.945, green: 0.945, blue: 0.953)
            : Color(red: 0.114, green: 0.114, blue: 0.122)
    }

    public static func secondaryText(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.635, green: 0.635, blue: 0.655)
            : Color(red: 0.427, green: 0.427, blue: 0.451)
    }

    public static func dividerColor(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.09) : Color.black.opacity(0.07)
    }

    // MARK: - Pool Gradients

    public static func primaryGradient(for pool: PoolKind, scheme: ColorScheme) -> LinearGradient {
        switch (pool, scheme) {
        case (.gemini, .light):
            return LinearGradient(
                colors: [
                    Color(red: 0.22, green: 0.52, blue: 0.98),
                    Color(red: 0.38, green: 0.40, blue: 0.95),
                    Color(red: 0.52, green: 0.32, blue: 0.94)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
        case (.gemini, .dark):
            return LinearGradient(
                colors: [
                    Color(red: 0.22, green: 0.74, blue: 0.98),
                    Color(red: 0.39, green: 0.45, blue: 0.98),
                    Color(red: 0.58, green: 0.42, blue: 0.98)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
        case (.antigravity, .light):
            return LinearGradient(
                colors: [
                    Color(red: 0.06, green: 0.74, blue: 0.56),
                    Color(red: 0.10, green: 0.78, blue: 0.68),
                    Color(red: 0.16, green: 0.70, blue: 0.82)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
        case (.antigravity, .dark):
            return LinearGradient(
                colors: [
                    Color(red: 0.18, green: 0.86, blue: 0.66),
                    Color(red: 0.18, green: 0.84, blue: 0.78),
                    Color(red: 0.28, green: 0.76, blue: 0.92)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
        @unknown default:
            return primaryGradient(for: pool, scheme: .light)
        }
    }

    public static func weeklyPastelGradient(for pool: PoolKind, scheme: ColorScheme) -> LinearGradient {
        switch (pool, scheme) {
        case (.gemini, .light):
            return LinearGradient(
                colors: [
                    Color(red: 0.58, green: 0.67, blue: 0.98),
                    Color(red: 0.67, green: 0.60, blue: 0.96)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
        case (.gemini, .dark):
            return LinearGradient(
                colors: [
                    Color(red: 0.45, green: 0.72, blue: 0.96).opacity(0.85),
                    Color(red: 0.58, green: 0.56, blue: 0.96).opacity(0.85)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
        case (.antigravity, .light):
            return LinearGradient(
                colors: [
                    Color(red: 0.46, green: 0.86, blue: 0.76),
                    Color(red: 0.54, green: 0.82, blue: 0.88)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
        case (.antigravity, .dark):
            return LinearGradient(
                colors: [
                    Color(red: 0.40, green: 0.86, blue: 0.74).opacity(0.85),
                    Color(red: 0.44, green: 0.80, blue: 0.90).opacity(0.85)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
        @unknown default:
            return weeklyPastelGradient(for: pool, scheme: .light)
        }
    }

    public static func accentColor(for pool: PoolKind) -> Color {
        switch pool {
        case .gemini:
            return Color(red: 0.36, green: 0.44, blue: 0.96)
        case .antigravity:
            return Color(red: 0.08, green: 0.76, blue: 0.64)
        }
    }

    public static func statusTint(for source: SnapshotDataSource) -> Color {
        switch source {
        case .accountSession, .localCache:
            return Color(red: 0.08, green: 0.74, blue: 0.54)
        case .stale:
            return Color(red: 0.94, green: 0.62, blue: 0.14)
        case .authRequired, .parseError:
            return Color(red: 0.92, green: 0.30, blue: 0.32)
        }
    }
}
