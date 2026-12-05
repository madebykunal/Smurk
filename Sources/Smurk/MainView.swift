import AppKit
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

// MARK: - Found video

struct MediaCard: View {
    @Environment(AppModel.self) private var model
    let info: MediaInfo

    private var downloadsPlaylist: Bool {
        info.kind == .playlist || (info.kind == .videoInPlaylist && model.wholePlaylist)
    }

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Thumbnail(url: info.thumbnail, isPlaylist: downloadsPlaylist)
                    .frame(width: 104, height: 58)
                VStack(alignment: .leading, spacing: 3) {
                    Text(info.title)
                        .font(.callout.weight(.semibold))
                        .lineLimit(2)
                    HStack(spacing: 5) {
                        if !info.isComplete {
                            ProgressView().controlSize(.mini)
                        }
                        Text(details)
                            .lineLimit(1)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if info.kind == .videoInPlaylist {
                Segmented(options: [(false, "Just this video"), (true, "Whole playlist")],
                          selection: $model.wholePlaylist)
            }

            Segmented(options: Format.allCases.map { ($0, $0.label) }, selection: $model.format)

            if model.format == .video {
                HStack {
                    Text("Quality")
                        .foregroundStyle(.secondary)
                    Spacer()
                    MenuPicker(options: Quality.allCases, selection: $model.quality) { $0.label }
                }
                .font(.callout)
            }

            Button {
                model.startDownload()
            } label: {
                Label(buttonTitle, systemImage: "arrow.down")
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .background(.quinary, in: .rect(cornerRadius: 14, style: .continuous))
    }

    private var details: String {
        if !info.isComplete { return info.details.isEmpty ? "Checking…" : "\(info.details) · Checking…" }
        if info.kind == .videoInPlaylist && model.wholePlaylist { return "Whole playlist" }
        return info.details
    }

    private var buttonTitle: String {
        if downloadsPlaylist {
            if let count = info.itemCount { return "Download all \(count)" }
            return "Download playlist"
        }
        return model.format == .audio ? "Download MP3" : "Download"
    }
}

struct Thumbnail: View {
    let url: URL?
    var isPlaylist = false

    var body: some View {
        ZStack {
            Rectangle().fill(.quaternary)
            AsyncImage(url: url) { phase in
                if let image = phase.image {
                    image.resizable().aspectRatio(contentMode: .fill)
                } else {
                    Image(systemName: "play.rectangle")
                        .foregroundStyle(.tertiary)
                }
            }
            if isPlaylist {
                Image(systemName: "list.bullet")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(4)
                    .background(.black.opacity(0.55), in: .rect(cornerRadius: 4))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(4)
            }
        }
        .clipShape(.rect(cornerRadius: 8, style: .continuous))
    }
}

// MARK: - Downloads

struct DownloadsList: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        // Only what's happening now — finished downloads leave the list on their own.
        if model.jobs.count <= 4 {
            rows
        } else {
            ScrollView { rows }
                .frame(height: 280)
        }
    }

    private var rows: some View {
        VStack(spacing: 4) {
            ForEach(model.jobs) { JobRow(job: $0) }
        }
    }
}

struct JobRow: View {
    @Environment(AppModel.self) private var model
    let job: DownloadJob
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            Thumbnail(url: job.thumbnail, isPlaylist: job.isPlaylist)
                .frame(width: 64, height: 36)
                .overlay(alignment: .bottomLeading) {
                    if job.format == .audio {
                        Image(systemName: "music.note")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(3)
                            .background(.black.opacity(0.55), in: .circle)
                            .padding(3)
                    }
                }

            VStack(alignment: .leading, spacing: 4) {
                Text(job.title)
                    .font(.callout)
                    .lineLimit(1)
                if job.isActive {
                    ProgressView(value: job.state == .starting ? nil : job.progress)
                        .progressViewStyle(.linear)
                        .controlSize(.small)
                }
                Text(statusText)
                    .font(.caption)
                    .foregroundStyle(statusColor)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailingButton
        }
        .padding(8)
        .background(hovering ? AnyShapeStyle(.quinary) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 10, style: .continuous))
        .contentShape(.rect)
        .onHover { hovering = $0 }
        .onTapGesture(count: 2) { if job.state == .done { model.open(job) } }
        .contextMenu {
            if job.state == .done {
                Button("Open") { model.open(job) }
                Button("Show in Finder") { model.reveal(job) }
            }
            if job.isActive {
                Button("Stop") { model.cancel(job) }
            } else {
                Button("Remove from list") { model.remove(job) }
            }
        }
        .help(job.state == .done ? "Double-click to open" : "")
    }

    @ViewBuilder
    private var trailingButton: some View {
        switch job.state {
        case .starting, .downloading, .finishing:
            iconButton("xmark.circle.fill", help: "Stop") { model.cancel(job) }
        case .done:
            iconButton("magnifyingglass.circle.fill", help: "Show in Finder") { model.reveal(job) }
        case .failed, .cancelled:
            HStack(spacing: 2) {
                iconButton("arrow.clockwise.circle.fill", help: "Try again") { model.retry(job) }
                iconButton("xmark.circle.fill", help: "Dismiss") { model.remove(job) }
            }
        }
    }

    private func iconButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 18))
                .symbolRenderingMode(.hierarchical)
        }
        .buttonStyle(.borderless)
        .foregroundStyle(.secondary)
        .help(help)
    }

    private var position: String {
        job.totalItems > 0 ? "\(job.currentItem) of \(job.totalItems)" : "Item \(job.currentItem)"
    }

    private var statusText: String {
        switch job.state {
        case .starting:
            return "Starting…"
        case .downloading:
            let left = formatTimeLeft(job.eta)
            let lead = job.isPlaylist ? position : "\(Int(job.progress * 100))%"
            return [lead, left].compactMap { $0 }.joined(separator: " · ")
        case .finishing:
            let base = job.format == .audio ? "Making the MP3…" : "Finishing up…"
            return job.isPlaylist ? "\(position) · \(base)" : base
        case .done:
            let what = job.files.count > 1 ? "\(job.files.count) files saved" : "Saved"
            return "\(what) to \(job.folder.lastPathComponent)"
        case .failed(let message):
            return message
        case .cancelled:
            return "Stopped"
        }
    }

    private var statusColor: Color {
        switch job.state {
        case .failed: .orange
        case .done: .green
        default: .secondary
        }
    }
}
