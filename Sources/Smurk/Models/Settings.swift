import Foundation

/// Keys for the few things Smurk remembers (stored in UserDefaults).
enum Settings {
    static let saveFolder = "saveFolder"
    static let format = "format"
    static let quality = "quality"
    static let audioFormat = "audioFormat"
    static let loginsFrom = "loginsFrom"
    static let lastUpdateCheck = "lastUpdateCheck"

    static var saveFolderURL: URL {
        if let path = UserDefaults.standard.string(forKey: saveFolder), !path.isEmpty {
            return URL(filePath: path, directoryHint: .isDirectory)
        }
        return .downloadsDirectory
    }
}

nonisolated enum Format: String, CaseIterable, Identifiable {
    case video, audio
    var id: String { rawValue }
    var label: String { self == .video ? "Video" : "Audio" }
}

/// Video resolutions. yt-dlp picks the highest one available up to the limit,
/// so "4K" on a 1080p video simply gets 1080p.
nonisolated enum Quality: String, CaseIterable, Identifiable {
    case best, p4320, p2160, p1440, p1080, p720, p480, p360

    var id: String { rawValue }

    var label: String {
        switch self {
        case .best: "Best Available"
        case .p4320: "8K (4320p)"
        case .p2160: "4K (2160p)"
        case .p1440: "2K (1440p)"
        case .p1080: "Full HD (1080p)"
        case .p720: "HD (720p)"
        case .p480: "SD (480p)"
        case .p360: "Small (360p)"
        }
    }

    var height: Int? {
        switch self {
        case .best: nil
        case .p4320: 4320
        case .p2160: 2160
        case .p1440: 1440
        case .p1080: 1080
        case .p720: 720
        case .p480: 480
        case .p360: 360
        }
    }

    /// yt-dlp format sorting: highest resolution up to the limit, then H.264 + AAC so files
    /// play everywhere on a Mac. Above 1080p most sites only offer AV1 or VP9, which are used then.
    var sortOrder: String {
        let res = height.map { "res:\($0)" } ?? "res"
        return "\(res),vcodec:h264,acodec:m4a"
    }
}

/// What audio downloads are saved as.
nonisolated enum AudioFormat: String, CaseIterable, Identifiable {
    case mp3, m4a, opus, flac, alac, wav, original

    var id: String { rawValue }

    var label: String {
        switch self {
        case .mp3: "MP3"
        case .m4a: "AAC (M4A)"
        case .opus: "Opus"
        case .flac: "FLAC (Lossless)"
        case .alac: "ALAC (Apple Lossless)"
        case .wav: "WAV (Uncompressed)"
        case .original: "Original"
        }
    }

    /// Short name for buttons ("Download MP3").
    var shortName: String {
        switch self {
        case .mp3: "MP3"
        case .m4a: "M4A"
        case .opus: "Opus"
        case .flac: "FLAC"
        case .alac: "ALAC"
        case .wav: "WAV"
        case .original: "Audio"
        }
    }

    /// Lossless formats can't add quality the source doesn't have, but they avoid
    /// losing any more of it when the file is edited later.
    var isLossless: Bool { [.flac, .alac, .wav].contains(self) }

    /// yt-dlp arguments: which stream to fetch and how to convert it.
    var arguments: [String] {
        switch self {
        case .mp3:
            ["-f", "ba/b", "-x", "--audio-format", "mp3", "--audio-quality", "0", "--embed-thumbnail"]
        case .m4a:
            // AAC sources are copied without re-encoding.
            ["-f", "ba[acodec^=mp4a]/ba/b", "-x", "--audio-format", "m4a", "--audio-quality", "0", "--embed-thumbnail"]
        case .opus:
            // Opus sources (most of YouTube) are copied without re-encoding.
            ["-f", "ba[acodec=opus]/ba/b", "-x", "--audio-format", "opus", "--audio-quality", "160K", "--embed-thumbnail"]
        case .flac:
            ["-f", "ba/b", "-x", "--audio-format", "flac", "--embed-thumbnail"]
        case .alac:
            // yt-dlp drops its own "-acodec alac" for this format, so it's passed explicitly.
            ["-f", "ba/b", "-x", "--audio-format", "alac", "--postprocessor-args", "ExtractAudio+ffmpeg_o:-c:a alac",
             "--embed-thumbnail"]
        case .wav:
            ["-f", "ba/b", "-x", "--audio-format", "wav"]
        case .original:
            ["-f", "ba/b", "-x"]
        }
    }
}

/// Browsers yt-dlp can borrow sign-ins from (for videos that need you to be logged in).
enum LoginSource: String, CaseIterable, Identifiable {
    case none, safari, chrome, firefox, brave, edge

    var id: String { rawValue }

    var label: String {
        switch self {
        case .none: "Don’t use"
        case .safari: "Safari"
        case .chrome: "Chrome"
        case .firefox: "Firefox"
        case .brave: "Brave"
        case .edge: "Edge"
        }
    }

    static var current: LoginSource {
        LoginSource(rawValue: UserDefaults.standard.string(forKey: Settings.loginsFrom) ?? "") ?? .none
    }

    /// Value for yt-dlp's --cookies-from-browser.
    var browser: String? { self == .none ? nil : rawValue }
}
