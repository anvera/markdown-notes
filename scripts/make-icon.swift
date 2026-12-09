// Draws the Markdown Notes app icon and writes Support/AppIcon.icns.
// Usage (from the repository root): swift scripts/make-icon.swift
//
// Design: an indigo macOS-style rounded square holding a white note page with a folded
// corner, a few text lines, and the Markdown "M↓" mark (public domain, by Dustin Curtis).

import AppKit

let canvas: CGFloat = 1024

func color(_ hex: UInt32, alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha)
}

func drawIcon() {
    // Background: Apple's icon grid uses an 824 pt body centered on a 1024 canvas.
    let body = NSRect(x: 100, y: 100, width: 824, height: 824)
    let bodyPath = NSBezierPath(roundedRect: body, xRadius: 185, yRadius: 185)

    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
    shadow.shadowOffset = NSSize(width: 0, height: -12)
    shadow.shadowBlurRadius = 28
    shadow.set()
    color(0x4650E0).setFill()
    bodyPath.fill()
    NSGraphicsContext.restoreGraphicsState()

    NSGradient(starting: color(0x6A7BFF), ending: color(0x3236C4))!
        .draw(in: bodyPath, angle: -90)

    // Note page with a folded top-right corner.
    let page = NSRect(x: 262, y: 190, width: 500, height: 620)
    let fold: CGFloat = 130
    let radius: CGFloat = 40
    let pagePath = NSBezierPath()
    pagePath.move(to: NSPoint(x: page.minX + radius, y: page.minY))
    pagePath.line(to: NSPoint(x: page.maxX - radius, y: page.minY))
    pagePath.appendArc(withCenter: NSPoint(x: page.maxX - radius, y: page.minY + radius),
                       radius: radius, startAngle: 270, endAngle: 360)
    pagePath.line(to: NSPoint(x: page.maxX, y: page.maxY - fold))
    pagePath.line(to: NSPoint(x: page.maxX - fold, y: page.maxY))
    pagePath.line(to: NSPoint(x: page.minX + radius, y: page.maxY))
    pagePath.appendArc(withCenter: NSPoint(x: page.minX + radius, y: page.maxY - radius),
                       radius: radius, startAngle: 90, endAngle: 180)
    pagePath.line(to: NSPoint(x: page.minX, y: page.minY + radius))
    pagePath.appendArc(withCenter: NSPoint(x: page.minX + radius, y: page.minY + radius),
                       radius: radius, startAngle: 180, endAngle: 270)
    pagePath.close()

    NSGraphicsContext.saveGraphicsState()
    let pageShadow = NSShadow()
    pageShadow.shadowColor = NSColor.black.withAlphaComponent(0.25)
    pageShadow.shadowOffset = NSSize(width: 0, height: -10)
    pageShadow.shadowBlurRadius = 24
    pageShadow.set()
    NSColor.white.setFill()
    pagePath.fill()
    NSGraphicsContext.restoreGraphicsState()

    // The fold.
    let foldPath = NSBezierPath()
    foldPath.move(to: NSPoint(x: page.maxX - fold, y: page.maxY))
    foldPath.line(to: NSPoint(x: page.maxX - fold, y: page.maxY - fold + 24))
    foldPath.appendArc(withCenter: NSPoint(x: page.maxX - fold + 24, y: page.maxY - fold + 24),
                       radius: 24, startAngle: 180, endAngle: 270)
    foldPath.line(to: NSPoint(x: page.maxX, y: page.maxY - fold))
    foldPath.close()
    color(0xD5DAF7).setFill()
    foldPath.fill()

    // Text lines.
    color(0xC9CEEA).setFill()
    for (y, width) in [(700.0, 280.0), (640.0, 380.0), (580.0, 330.0)] {
        NSBezierPath(roundedRect: NSRect(x: 322, y: y, width: width, height: 28), xRadius: 14, yRadius: 14).fill()
    }

    // Markdown mark: "M" and a down arrow.
    let ink = color(0x3236C4)
    ink.setStroke()
    let m = NSBezierPath()
    m.lineWidth = 58
    m.lineJoinStyle = .miter
    m.lineCapStyle = .butt
    m.move(to: NSPoint(x: 352, y: 272))
    m.line(to: NSPoint(x: 352, y: 490))
    m.line(to: NSPoint(x: 437, y: 395))
    m.line(to: NSPoint(x: 522, y: 490))
    m.line(to: NSPoint(x: 522, y: 272))
    m.stroke()

    let stem = NSBezierPath()
    stem.lineWidth = 58
    stem.move(to: NSPoint(x: 637, y: 490))
    stem.line(to: NSPoint(x: 637, y: 370))
    stem.stroke()

    ink.setFill()
    let head = NSBezierPath()
    head.move(to: NSPoint(x: 557, y: 385))
    head.line(to: NSPoint(x: 717, y: 385))
    head.line(to: NSPoint(x: 637, y: 268))
    head.close()
    head.fill()
}

func renderPNG(size: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: size, height: size)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current?.imageInterpolation = .high
    let scale = CGFloat(size) / canvas
    NSGraphicsContext.current?.cgContext.scaleBy(x: scale, y: scale)
    drawIcon()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try! FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

for points in [16, 32, 128, 256, 512] {
    try! renderPNG(size: points).write(to: iconset.appendingPathComponent("icon_\(points)x\(points).png"))
    try! renderPNG(size: points * 2).write(to: iconset.appendingPathComponent("icon_\(points)x\(points)@2x.png"))
}

let output = root.appendingPathComponent("Support/AppIcon.icns")
let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", output.path]
try! iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else {
    FileHandle.standardError.write(Data("iconutil failed\n".utf8))
    exit(1)
}
// Also keep a large PNG preview next to the .icns for reviewing the design.
try! renderPNG(size: 1024).write(to: root.appendingPathComponent("Support/AppIcon-1024.png"))
print("Wrote \(output.path)")
