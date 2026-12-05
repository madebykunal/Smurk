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

/// A compact text-style menu (“Full HD (1080p) ⌃⌄”) that never grows wider than its text.
struct MenuPicker<Value: Hashable & Identifiable>: View {
    let options: [Value]
    @Binding var selection: Value
    let title: (Value) -> String

    var body: some View {
        Menu {
            Picker(selection: $selection) {
                ForEach(options) { Text(title($0)).tag($0) }
            } label: { EmptyView() }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            Text("\(title(selection))  \(Image(systemName: "chevron.up.chevron.down"))")
        }
        .menuStyle(.button)
        .buttonStyle(.borderless)
        .menuIndicator(.hidden)
        .fixedSize()
    }
}

/// Full-width two-or-more option switch (“Video | Audio (MP3)”).
struct Segmented<Value: Hashable>: View {
    let options: [(value: Value, title: String)]
    @Binding var selection: Value
    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.value) { option in
                let selected = option.value == selection
                Button {
                    withAnimation(.smooth(duration: 0.2)) { selection = option.value }
                } label: {
                    Text(option.title)
                        .font(.callout.weight(selected ? .semibold : .regular))
                        .foregroundStyle(selected ? .primary : .secondary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background {
                            if selected {
                                Capsule()
                                    .fill(.background)
                                    .shadow(color: .black.opacity(0.12), radius: 1, y: 0.5)
                                    .matchedGeometryEffect(id: "selection", in: namespace)
                            }
                        }
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(.quaternary.opacity(0.7), in: .capsule)
    }
}

/// Small solid yellow pill (used for “Paste”). Dims when pressed, brightens on hover.
struct PillButtonStyle: ButtonStyle {
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(.titleAndIcon)
            .font(.callout.weight(.semibold))
            .foregroundStyle(Brand.ink)
            .padding(.horizontal, 11)
            .padding(.vertical, 5)
            .background(Brand.yellow.opacity(configuration.isPressed ? 0.75 : 1), in: .capsule)
            .overlay(Capsule().fill(.white.opacity(hovering && !configuration.isPressed ? 0.15 : 0)))
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.smooth(duration: 0.12), value: configuration.isPressed)
            .onHover { hovering = $0 }
            .contentShape(.capsule)
    }
}
