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
                    Color(red: 0.965, green: 0.975, blue: 0.992),
                    Color(red: 0.935, green: 0.950, blue: 0.978)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .dark:
            return LinearGradient(
                colors: [
                    Color(red: 0.085, green: 0.102, blue: 0.145),
                    Color(red: 0.062, green: 0.075, blue: 0.110)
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
            return Color.white.opacity(0.84)
        case .dark:
            return Color(red: 0.125, green: 0.150, blue: 0.205).opacity(0.86)
        @unknown default:
            return Color.white.opacity(0.84)
        }
    }

    public static func cardBorder(for scheme: ColorScheme) -> Color {
        switch scheme {
        case .light:
            return Color.black.opacity(0.08)
        case .dark:
            return Color.white.opacity(0.11)
        @unknown default:
            return Color.black.opacity(0.08)
        }
    }

    public static func trackFill(for scheme: ColorScheme) -> Color {
        switch scheme {
        case .light:
            return Color(red: 0.87, green: 0.89, blue: 0.93).opacity(0.72)
        case .dark:
            return Color.white.opacity(0.11)
        @unknown default:
            return Color.gray.opacity(0.25)
        }
    }

    public static func primaryText(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.95, green: 0.97, blue: 1.0)
            : Color(red: 0.10, green: 0.13, blue: 0.20)
    }

    public static func secondaryText(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.68, green: 0.73, blue: 0.82)
            : Color(red: 0.40, green: 0.45, blue: 0.54)
    }

    public static func dividerColor(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.08)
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
