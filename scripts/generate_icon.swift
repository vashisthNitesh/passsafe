import AppKit
import CoreGraphics
import Foundation

// Renders a crisp, glossy macOS-style PassSafe icon (obsidian rounded squircle + emerald shield + keyhole)
let outputIconset = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Resources/AppIcon.iconset"
let fm = FileManager.default
try? fm.removeItem(atPath: outputIconset)
try fm.createDirectory(atPath: outputIconset, withIntermediateDirectories: true)

func renderIcon(size: Int) -> NSImage {
    let s = CGFloat(size)
    let image = NSImage(size: NSSize(width: s, height: s))
    image.lockFocus()

    guard let ctx = NSGraphicsContext.current?.cgContext else {
        image.unlockFocus()
        return image
    }

    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    // macOS standard icon inset margin (matches Big Sur+ rounded squircle)
    let inset = s * 0.095
    let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let radius = rect.width * 0.225
    let bgPath = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)

    // Subtle drop shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.025), blur: s * 0.06, color: NSColor.black.withAlphaComponent(0.35).cgColor)
    ctx.addPath(bgPath)
    ctx.setFillColor(NSColor(calibratedRed: 0.05, green: 0.09, blue: 0.12, alpha: 1.0).cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    // Clip to squircle for internal gradients
    ctx.saveGState()
    ctx.addPath(bgPath)
    ctx.clip()

    let colorSpace = CGColorSpaceCreateDeviceRGB()

    // Rich dark obsidian-to-deep-teal gradient
    let bgColors = [
        NSColor(calibratedRed: 0.04, green: 0.14, blue: 0.16, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.05, green: 0.08, blue: 0.12, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.02, green: 0.04, blue: 0.07, alpha: 1.0).cgColor
    ] as CFArray
    if let bgGradient = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 0.55, 1.0]) {
        ctx.drawLinearGradient(
            bgGradient,
            start: CGPoint(x: s * 0.5, y: s - inset),
            end: CGPoint(x: s * 0.5, y: inset),
            options: []
        )
    }

    // Soft emerald radial glow behind shield
    let glowColors = [
        NSColor(calibratedRed: 0.06, green: 0.78, blue: 0.55, alpha: 0.50).cgColor,
        NSColor(calibratedRed: 0.02, green: 0.65, blue: 0.72, alpha: 0.18).cgColor,
        NSColor.clear.cgColor
    ] as CFArray
    if let glow = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 0.45, 1.0]) {
        let center = CGPoint(x: s * 0.5, y: s * 0.52)
        ctx.drawRadialGradient(glow, startCenter: center, startRadius: 0, endCenter: center, endRadius: s * 0.42, options: [])
    }

    // Draw outer subtle rim light
    ctx.addPath(bgPath)
    ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.16).cgColor)
    ctx.setLineWidth(max(1.0, s * 0.008))
    ctx.strokePath()

    // Draw geometric shield path
    let cx = s * 0.5
    let shieldTop = s * 0.78
    let shieldBottom = s * 0.21
    let shieldHalfW = s * 0.265
    let shoulderY = s * 0.68

    let shield = CGMutablePath()
    shield.move(to: CGPoint(x: cx, y: shieldTop))
    shield.addCurve(
        to: CGPoint(x: cx + shieldHalfW, y: shoulderY),
        control1: CGPoint(x: cx + shieldHalfW * 0.45, y: shieldTop - s * 0.015),
        control2: CGPoint(x: cx + shieldHalfW * 0.85, y: shoulderY + s * 0.04)
    )
    shield.addLine(to: CGPoint(x: cx + shieldHalfW, y: s * 0.49))
    shield.addCurve(
        to: CGPoint(x: cx, y: shieldBottom),
        control1: CGPoint(x: cx + shieldHalfW, y: s * 0.34),
        control2: CGPoint(x: cx + shieldHalfW * 0.38, y: shieldBottom + s * 0.05)
    )
    shield.addCurve(
        to: CGPoint(x: cx - shieldHalfW, y: s * 0.49),
        control1: CGPoint(x: cx - shieldHalfW * 0.38, y: shieldBottom + s * 0.05),
        control2: CGPoint(x: cx - shieldHalfW, y: s * 0.34)
    )
    shield.addLine(to: CGPoint(x: cx - shieldHalfW, y: shoulderY))
    shield.addCurve(
        to: CGPoint(x: cx, y: shieldTop),
        control1: CGPoint(x: cx - shieldHalfW * 0.85, y: shoulderY + s * 0.04),
        control2: CGPoint(x: cx - shieldHalfW * 0.45, y: shieldTop - s * 0.015)
    )
    shield.closeSubpath()

    // Shield drop shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.02), blur: s * 0.05, color: NSColor(calibratedRed: 0.03, green: 0.65, blue: 0.45, alpha: 0.55).cgColor)
    ctx.addPath(shield)
    ctx.setFillColor(NSColor(calibratedRed: 0.06, green: 0.72, blue: 0.50, alpha: 1.0).cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    // Shield gradient fill
    ctx.saveGState()
    ctx.addPath(shield)
    ctx.clip()
    let shieldColors = [
        NSColor(calibratedRed: 0.28, green: 0.90, blue: 0.68, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.06, green: 0.73, blue: 0.51, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.03, green: 0.55, blue: 0.68, alpha: 1.0).cgColor
    ] as CFArray
    if let sg = CGGradient(colorsSpace: colorSpace, colors: shieldColors, locations: [0.0, 0.5, 1.0]) {
        ctx.drawLinearGradient(sg, start: CGPoint(x: cx - shieldHalfW, y: shieldTop), end: CGPoint(x: cx + shieldHalfW, y: shieldBottom), options: [])
    }

    // Subtle specular highlight across top-left of shield
    let highlightColors = [
        NSColor.white.withAlphaComponent(0.32).cgColor,
        NSColor.white.withAlphaComponent(0.0).cgColor
    ] as CFArray
    if let hg = CGGradient(colorsSpace: colorSpace, colors: highlightColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(hg, start: CGPoint(x: cx - shieldHalfW, y: shieldTop), end: CGPoint(x: cx, y: s * 0.46), options: [])
    }
    ctx.restoreGState()

    // Shield crisp inner border
    ctx.addPath(shield)
    ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.38).cgColor)
    ctx.setLineWidth(max(1.0, s * 0.012))
    ctx.strokePath()

    // Draw dark obsidian keyhole in center of shield
    let holeCenterY = s * 0.535
    let holeRadius = s * 0.068
    let keyhole = CGMutablePath()
    keyhole.addArc(center: CGPoint(x: cx, y: holeCenterY), radius: holeRadius, startAngle: 0, endAngle: .pi * 2, clockwise: false)

    let stemW = s * 0.066
    let stemH = s * 0.12
    let stemRect = CGRect(x: cx - stemW / 2, y: holeCenterY - stemH - s * 0.018, width: stemW, height: stemH)
    keyhole.addRoundedRect(in: stemRect, cornerWidth: stemW * 0.35, cornerHeight: stemW * 0.35)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.008), blur: s * 0.012, color: NSColor.black.withAlphaComponent(0.25).cgColor)
    ctx.addPath(keyhole)
    ctx.setFillColor(NSColor(calibratedRed: 0.04, green: 0.11, blue: 0.14, alpha: 0.92).cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    ctx.restoreGState() // end squircle clip
    image.unlockFocus()
    return image
}

func savePNG(_ image: NSImage, to path: String) throws {
    guard let tiff = image.tiffRepresentation,
          let rep = NSBitmapImageRep(data: tiff),
          let png = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "IconGen", code: 1)
    }
    try png.write(to: URL(fileURLWithPath: path))
}

let specs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for (filename, px) in specs {
    let img = renderIcon(size: px)
    try savePNG(img, to: "\(outputIconset)/\(filename)")
}

print("Generated iconset at \(outputIconset)")
