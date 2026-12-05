import Foundation

/// What Smurk found at a link.
nonisolated struct MediaInfo: Equatable {
    nonisolated enum Kind: Equatable {
        case single
        case playlist
        /// A link to one video that also belongs to a playlist (…watch?v=…&list=…).
        case videoInPlaylist
    }

    var url: String
    var kind: Kind
    var title: String
    var details: String
    var thumbnail: URL?
    var itemCount: Int?
    /// False while only the quick preview is known; the full lookup is still running.
    var isComplete: Bool
    /// yt-dlp’s full answer, saved so the download can skip looking the video up again.
    var infoFile: URL?
    /// The resolutions and audio tracks the video really has (empty for playlists and previews).
    var videoOptions: [VideoChoice] = []
    var audioTracks: [AudioChoice] = []
    var fetchedAt = Date.now

    static func kind(of url: URL) -> Kind {
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard let list = query.first(where: { $0.name == "list" })?.value, !list.isEmpty else { return .single }
        let hasVideo = query.contains { $0.name == "v" } || url.host()?.lowercased() == "youtu.be"
        guard hasVideo else { return .playlist }
        // "RD…" lists are YouTube’s endless mixes, not real playlists.
        return list.hasPrefix("RD") ? .single : .videoInPlaylist
    }
}
