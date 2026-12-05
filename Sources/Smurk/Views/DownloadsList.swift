import SwiftUI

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
            let base = job.format == .audio ? "Converting the audio…" : "Finishing up…"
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
