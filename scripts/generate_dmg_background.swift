import AppKit
import CoreGraphics

let width: CGFloat = 560
let height: CGFloat = 360
let scale: CGFloat = 2

guard let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: Int(width * scale),
    pixelsHigh: Int(height * scale),
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
) else {
    fatalError("Failed to create bitmap representation")
}
rep.size = NSSize(width: width, height: height)

NSGraphicsContext.saveGraphicsState()
let context = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.current = context

// Clean light installer background
let bgColor = NSColor(calibratedRed: 0.975, green: 0.980, blue: 0.992, alpha: 1.0)
bgColor.setFill()
NSRect(x: 0, y: 0, width: width, height: height).fill()

// Subtle aurora accent at top
if let gradient = NSGradient(colors: [
    NSColor(calibratedRed: 0.25, green: 0.52, blue: 0.96, alpha: 0.08),
    NSColor(calibratedRed: 0.25, green: 0.52, blue: 0.96, alpha: 0.0)
]) {
    gradient.draw(
        fromCenter: NSPoint(x: width / 2, y: height - 48),
        radius: 0,
        toCenter: NSPoint(x: width / 2, y: height - 48),
        radius: 260,
        options: []
    )
}

// Header: AppIcon + "GQuota"
let iconPath = "Apps/GQuotaMac/Assets.xcassets/AppIcon.appiconset/AppIcon-128x128@2x.png"
let title = "GQuota" as NSString
let titleAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 25, weight: .bold),
    .foregroundColor: NSColor(calibratedRed: 0.09, green: 0.11, blue: 0.15, alpha: 1.0)
]
let titleSize = title.size(withAttributes: titleAttrs)
let iconDrawSize: CGFloat = 34
let headerSpacing: CGFloat = 9
let totalHeaderWidth = iconDrawSize + headerSpacing + titleSize.width
let headerStartX = (width - totalHeaderWidth) / 2
let headerY = height - 68

if let appIcon = NSImage(contentsOfFile: iconPath) {
    appIcon.draw(in: NSRect(x: headerStartX, y: headerY - 3, width: iconDrawSize, height: iconDrawSize))
}
title.draw(at: NSPoint(x: headerStartX + iconDrawSize + headerSpacing, y: headerY), withAttributes: titleAttrs)

// Curved arrow between GQuota.app (150, 180) and Applications (410, 180)
let iconCenterY: CGFloat = 180
let arrowY = height - iconCenterY

let arrowPath = NSBezierPath()
arrowPath.move(to: NSPoint(x: 230, y: arrowY))
arrowPath.curve(
    to: NSPoint(x: 326, y: arrowY),
    controlPoint1: NSPoint(x: 258, y: arrowY + 23),
    controlPoint2: NSPoint(x: 298, y: arrowY + 23)
)
arrowPath.lineWidth = 4.2
arrowPath.lineCapStyle = .round
NSColor(calibratedRed: 0.16, green: 0.20, blue: 0.28, alpha: 0.85).setStroke()
arrowPath.stroke()

let headPath = NSBezierPath()
headPath.move(to: NSPoint(x: 332, y: arrowY - 3))
headPath.line(to: NSPoint(x: 315, y: arrowY + 9))
headPath.line(to: NSPoint(x: 319, y: arrowY - 8))
headPath.close()
NSColor(calibratedRed: 0.16, green: 0.20, blue: 0.28, alpha: 0.85).setFill()
headPath.fill()

NSGraphicsContext.restoreGraphicsState()

let pngData = rep.representation(using: .png, properties: [:])!
try pngData.write(to: URL(fileURLWithPath: "scripts/dmg-background.png"))
print("Generated scripts/dmg-background.png (\(pngData.count) bytes)")
