import SwiftUI

/// The video Smurk found, with the choices for downloading it.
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

            HStack {
                Text(model.format == .video ? "Quality" : "Format")
                    .foregroundStyle(.secondary)
                Spacer()
                if model.format == .video {
                    MenuPicker(options: Quality.allCases, selection: $model.quality) { $0.label }
                        .help("Gets the highest quality the video has, up to this. Above 1080p, videos often use AV1 or VP9.")
                } else {
                    MenuPicker(options: AudioFormat.allCases, selection: $model.audioFormat) { $0.label }
                }
            }
            .font(.callout)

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
        return model.format == .audio ? "Download \(model.audioFormat.shortName)" : "Download"
    }
}
