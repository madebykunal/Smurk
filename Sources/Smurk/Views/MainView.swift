import SwiftUI

/// The panel is always 360 points wide; only its height changes with the content.
let panelWidth: CGFloat = 360

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            if model.showingSettings {
                SettingsView()
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            } else {
                MainView()
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }
        }
        .frame(width: panelWidth)
        .fixedSize(horizontal: false, vertical: true)
        .clipped()
        .animation(.smooth(duration: 0.25), value: model.showingSettings)
    }
}

struct MainView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            LinkField()
            lookupSection
            if !model.jobs.isEmpty {
                DownloadsList()
            }
        }
        .padding(16)
        .frame(width: panelWidth)
        .animation(.smooth(duration: 0.25), value: model.lookup)
        .animation(.smooth(duration: 0.25), value: model.jobs.map(\.id))
    }

    /// Centered title with Settings on the right, like a system popover.
    private var header: some View {
        ZStack {
            Text("Smurk")
                .font(.headline)
            HStack {
                Spacer()
                Button {
                    model.showingSettings = true
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 14, weight: .medium))
                        .overlay(alignment: .topTrailing) {
                            if model.tools.hasUpdates {
                                Circle().fill(Color.accentColor).frame(width: 6, height: 6).offset(x: 3, y: -2)
                            }
                        }
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help("Settings")
            }
        }
    }

    @ViewBuilder
    private var lookupSection: some View {
        switch model.lookup {
        case .idle:
            if let browser = model.browser.lastBrowser, model.link.isEmpty {
                Button {
                    model.useBrowserTab()
                } label: {
                    Label("Get the video from your \(browser.name) tab", systemImage: "safari")
                        .font(.callout)
                        .lineLimit(1)
                }
                .buttonStyle(.borderless)
                .transition(.opacity)
            }
        case .looking:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Looking for the video…")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
            .transition(.opacity)
        case .failed(let message):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(.orange)
                Text(message)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .transition(.opacity)
        case .found(let info):
            MediaCard(info: info)
                .transition(.opacity)
        }
    }

}

// MARK: - Link field

struct LinkField: View {
    @Environment(AppModel.self) private var model
    @FocusState private var focused: Bool

    var body: some View {
        @Bindable var model = model
        HStack(spacing: 8) {
            Image(systemName: "link")
                .foregroundStyle(.secondary)
            TextField("Paste a video link", text: $model.link)
                .textFieldStyle(.plain)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity)
                .focused($focused)
                .onSubmit { model.lookUp() }
                .onChange(of: model.link) { old, new in
                    // Pasting into an empty field starts looking right away.
                    if old.isEmpty, new.count > 8, new.contains(".") { model.lookUp() }
                }
            if model.link.isEmpty {
                Button("Paste", systemImage: "doc.on.clipboard") { model.pasteAndLookUp() }
                    .buttonStyle(PillButtonStyle())
                    .help("Paste the link you copied")
            } else {
                Button {
                    model.reset()
                    focused = true
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.borderless)
                .help("Clear")
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .padding(.vertical, 6)
        .frame(minHeight: 38)
        .background(.quinary, in: .capsule)
        .overlay {
            Capsule()
                .strokeBorder(focused ? Color.accentColor.opacity(0.6) : .clear, lineWidth: 1.5)
        }
        .onAppear { focused = true }
    }
}
