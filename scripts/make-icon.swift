// Draws the app icon into an .iconset folder. Usage: swift scripts/make-icon.swift <out.iconset>
import AppKit

let outDir = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px) / 1024

    // Rounded-square body on the standard macOS icon grid.
    let body = NSBezierPath(roundedRect: NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s), xRadius: 185 * s, yRadius: 185 * s)
    NSGradient(starting: NSColor(srgbRed: 0.22, green: 0.72, blue: 0.47, alpha: 1),
               ending: NSColor(srgbRed: 0.08, green: 0.48, blue: 0.30, alpha: 1))!.draw(in: body, angle: -90)

    // A white sheet with a header row and grid lines.
    let sheet = NSRect(x: 210 * s, y: 330 * s, width: 604 * s, height: 480 * s)
    NSColor.white.setFill()
    NSBezierPath(roundedRect: sheet, xRadius: 30 * s, yRadius: 30 * s).fill()
    let rowH = sheet.height / 4
    NSGraphicsContext.current?.saveGraphicsState()
    NSBezierPath(roundedRect: sheet, xRadius: 30 * s, yRadius: 30 * s).addClip()
    NSColor(srgbRed: 0.80, green: 0.93, blue: 0.85, alpha: 1).setFill()
    NSRect(x: sheet.minX, y: sheet.maxY - rowH, width: sheet.width, height: rowH).fill()
    NSGraphicsContext.current?.restoreGraphicsState()
    NSColor(srgbRed: 0.65, green: 0.75, blue: 0.70, alpha: 1).setFill()
    for i in 1..<4 { NSRect(x: sheet.minX, y: sheet.minY + CGFloat(i) * rowH - 3 * s, width: sheet.width, height: 6 * s).fill() }
    for i in 1..<3 { NSRect(x: sheet.minX + CGFloat(i) * sheet.width / 3 - 3 * s, y: sheet.minY, width: 6 * s, height: sheet.height).fill() }

    // "CSV" label.
    let attrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 150 * s, weight: .heavy),
        .foregroundColor: NSColor.white,
    ]
    let label = "CSV" as NSString
    let size = label.size(withAttributes: attrs)
    label.draw(at: NSPoint(x: 512 * s - size.width / 2, y: 215 * s - size.height / 2), withAttributes: attrs)

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for (name, px) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128),
                   ("128x128@2x", 256), ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
    try render(px).write(to: outDir.appendingPathComponent("icon_\(name).png"))
}
