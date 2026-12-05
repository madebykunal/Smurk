import SwiftUI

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
