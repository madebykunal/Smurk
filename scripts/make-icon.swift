// Renders Smurk's app icon to an .iconset folder.
// Flat design: one solid color, one mark. No gradients, glows or shadows.
// Usage: swift make-icon.swift <output.iconset>
import AppKit

let output = URL(filePath: CommandLine.arguments[1], directoryHint: .isDirectory)
try? FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

let yellow = NSColor(srgbRed: 1.0, green: 0.80, blue: 0.20, alpha: 1)
let ink = NSColor(srgbRed: 0.11, green: 0.11, blue: 0.12, alpha: 1)

func render(size: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: 1024, height: 1024)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current!.imageInterpolation = .high

    // Flip so y grows downward, matching the in-app mark geometry.
    let flip = NSAffineTransform()
    flip.translateX(by: 0, yBy: 1024)
    flip.scaleX(by: 1, yBy: -1)
    flip.concat()

    // Standard macOS icon shape: 824×824 rounded square centered on a 1024 canvas.
    let body = NSRect(x: 100, y: 100, width: 824, height: 824)
    yellow.setFill()
    NSBezierPath(roundedRect: body, xRadius: 185, yRadius: 185).fill()

    // The mark: a down arrow dropping into a smirk (same geometry as the app and menu bar).
    let box = NSRect(x: 247, y: 232, width: 530, height: 530)
    func p(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
        NSPoint(x: box.minX + x * box.width, y: box.minY + y * box.height)
    }
    let mark = NSBezierPath()
    mark.move(to: p(0.50, 0.12)); mark.line(to: p(0.50, 0.56))
    mark.move(to: p(0.30, 0.38)); mark.line(to: p(0.50, 0.58)); mark.line(to: p(0.70, 0.38))
    mark.move(to: p(0.16, 0.70))
    mark.curve(to: p(0.86, 0.62), controlPoint1: p(0.34, 0.92), controlPoint2: p(0.70, 0.90))
    mark.lineWidth = 74
    mark.lineCapStyle = .round
    mark.lineJoinStyle = .round
    ink.setStroke()
    mark.stroke()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let sizes: [(name: String, px: Int)] = [
    ("icon_16x16", 16), ("icon_16x16@2x", 32), ("icon_32x32", 32), ("icon_32x32@2x", 64),
    ("icon_128x128", 128), ("icon_128x128@2x", 256), ("icon_256x256", 256), ("icon_256x256@2x", 512),
    ("icon_512x512", 512), ("icon_512x512@2x", 1024),
]
for (name, px) in sizes {
    try render(size: px).write(to: output.appending(path: name + ".png"))
}
print("Icon rendered to \(output.path)")
