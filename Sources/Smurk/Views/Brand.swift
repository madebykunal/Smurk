import AppKit
import SwiftUI

enum Brand {
    /// Flat, solid colors — the same ones used by the app icon.
    static let yellow = Color(red: 1.0, green: 0.80, blue: 0.20)
    static let ink = Color(red: 0.11, green: 0.11, blue: 0.12)

    /// The Smurk mark — a down arrow dropping into a smirk — in a unit square (y grows downward).
    static func markPath(in rect: CGRect) -> NSBezierPath {
        func p(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
            NSPoint(x: rect.minX + x * rect.width, y: rect.minY + y * rect.height)
        }
        let path = NSBezierPath()
        path.move(to: p(0.50, 0.12))
        path.line(to: p(0.50, 0.56))
        path.move(to: p(0.30, 0.38))
        path.line(to: p(0.50, 0.58))
        path.line(to: p(0.70, 0.38))
        // The smirk: a lopsided smile, higher on the right
        path.move(to: p(0.16, 0.70))
        path.curve(to: p(0.86, 0.62), controlPoint1: p(0.34, 0.92), controlPoint2: p(0.70, 0.90))
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        return path
    }

    /// Template image for the menu bar.
    static let menuBarImage: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { rect in
            let path = markPath(in: rect.insetBy(dx: 1, dy: 1))
            path.lineWidth = 1.9
            NSColor.black.setStroke()
            path.stroke()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Smurk"
        return image
    }()
}
