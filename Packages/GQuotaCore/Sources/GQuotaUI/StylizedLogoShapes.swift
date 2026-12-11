import SwiftUI
import GQuotaCore

#if canImport(AppKit)
import AppKit
#endif

/// Stylized rounded four-point sparkle geometric `Shape` (original vector, trademark-safe).
public struct FourPointSparkleShape: Shape {
    public init() {}

    public func path(in rect: CGRect) -> Path {
        let cx = rect.midX
        let cy = rect.midY
        let rx = rect.width * 0.5
        let ry = rect.height * 0.5
        let curvePull: CGFloat = 0.18

        var path = Path()
        path.move(to: CGPoint(x: cx, y: cy - ry))
        path.addQuadCurve(
            to: CGPoint(x: cx + rx, y: cy),
            control: CGPoint(x: cx + rx * curvePull, y: cy - ry * curvePull)
        )
        path.addQuadCurve(
            to: CGPoint(x: cx, y: cy + ry),
            control: CGPoint(x: cx + rx * curvePull, y: cy + ry * curvePull)
        )
        path.addQuadCurve(
            to: CGPoint(x: cx - rx, y: cy),
            control: CGPoint(x: cx - rx * curvePull, y: cy + ry * curvePull)
        )
        path.addQuadCurve(
            to: CGPoint(x: cx, y: cy - ry),
            control: CGPoint(x: cx - rx * curvePull, y: cy - ry * curvePull)
        )
        path.closeSubpath()
        return path
    }
}

/// Stylized geometric arch / delta emblem for Antigravity pool.
public struct AntigravityArchShape: Shape {
    public init() {}

    public func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        var path = Path()

        // Outer arch with open base curve
        path.move(to: CGPoint(x: rect.minX + w * 0.14, y: rect.maxY - h * 0.12))
        path.addCurve(
            to: CGPoint(x: rect.midX, y: rect.minY + h * 0.10),
            control1: CGPoint(x: rect.minX + w * 0.25, y: rect.minY + h * 0.35),
            control2: CGPoint(x: rect.midX - w * 0.12, y: rect.minY + h * 0.10)
        )
        path.addCurve(
            to: CGPoint(x: rect.maxX - w * 0.14, y: rect.maxY - h * 0.12),
            control1: CGPoint(x: rect.midX + w * 0.12, y: rect.minY + h * 0.10),
            control2: CGPoint(x: rect.maxX - w * 0.25, y: rect.minY + h * 0.35)
        )
        path.addQuadCurve(
            to: CGPoint(x: rect.midX, y: rect.midY + h * 0.08),
            control: CGPoint(x: rect.maxX - w * 0.28, y: rect.midY + h * 0.22)
        )
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + w * 0.14, y: rect.maxY - h * 0.12),
            control: CGPoint(x: rect.minX + w * 0.28, y: rect.midY + h * 0.22)
        )
        path.closeSubpath()
        return path
    }
}

/// Four-color stylized geometric logo view for each pool.
public struct PoolLogoBadge: View {
    public let pool: PoolKind
    public var size: CGFloat

    public init(pool: PoolKind, size: CGFloat = 14) {
        self.pool = pool
        self.size = size
    }

    public var body: some View {
        Group {
            switch pool {
            case .gemini:
                FourPointSparkleShape()
                    .fill(
                        AngularGradient(
                            colors: [
                                Color(red: 0.26, green: 0.52, blue: 0.96),
                                Color(red: 0.92, green: 0.26, blue: 0.21),
                                Color(red: 0.98, green: 0.74, blue: 0.02),
                                Color(red: 0.20, green: 0.66, blue: 0.33),
                                Color(red: 0.26, green: 0.52, blue: 0.96)
                            ],
                            center: .center
                        )
                    )
            case .antigravity:
                AntigravityArchShape()
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.20, green: 0.66, blue: 0.94),
                                Color(red: 0.08, green: 0.80, blue: 0.64),
                                Color(red: 0.42, green: 0.46, blue: 0.96),
                                Color(red: 0.96, green: 0.72, blue: 0.20)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }
        }
        .frame(width: size, height: size)
    }
}

/// 18x18 pt monochrome Spark Ring icon matching Concept 2 in the visual spec sheet.
/// Line width: 1.4 pt, centered 4-point sparkle with >= 1.2 pt clearance to the outer ring.
public struct SparkRingView: View {
    public let ratio: Double
    public var size: CGFloat
    public var foregroundColor: Color
    public var showTrack: Bool

    public init(
        ratio: Double,
        size: CGFloat = 18,
        foregroundColor: Color = .primary,
        showTrack: Bool = true
    ) {
        self.ratio = QuotaWindow.clamp(ratio)
        self.size = size
        self.foregroundColor = foregroundColor
        self.showTrack = showTrack
    }

    public var body: some View {
        let scale = size / 18.0
        let strokeWidth: CGFloat = 1.4 * scale
        // Ring radius inset by half stroke width: outer diameter ~16.0pt -> inner edge radius ~6.6pt
        // Sparkle radius ~4.1pt leaves ~2.5pt (>1.2pt) balanced clearance at 18pt
        let ringSize = size - strokeWidth - (1.0 * scale)
        let sparkleSize = 8.4 * scale

        ZStack {
            if showTrack {
                Circle()
                    .stroke(foregroundColor.opacity(0.22), lineWidth: strokeWidth)
                    .frame(width: ringSize, height: ringSize)
            }

            if ratio > 0 {
                Circle()
                    .trim(from: 0, to: max(0.04, ratio))
                    .stroke(
                        foregroundColor,
                        style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .frame(width: ringSize, height: ringSize)
            }

            FourPointSparkleShape()
                .fill(foregroundColor)
                .frame(width: sparkleSize, height: sparkleSize)
        }
        .frame(width: size, height: size)
    }
}

#if canImport(AppKit)
public enum SparkRingTemplateRenderer {
    /// Renders an adaptive 18x18 pt macOS Menu Bar template `NSImage`.
    @MainActor
    public static func makeTemplateImage(ratio: Double) -> NSImage? {
        let view = SparkRingView(ratio: ratio, size: 18, foregroundColor: .black, showTrack: true)
        let renderer = ImageRenderer(content: view)
        renderer.scale = NSScreen.main?.backingScaleFactor ?? 2.0
        guard let nsImage = renderer.nsImage else { return nil }
        nsImage.size = NSSize(width: 18, height: 18)
        nsImage.isTemplate = true
        return nsImage
    }
}
#endif
