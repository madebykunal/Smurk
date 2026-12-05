import Foundation

/// Keys for the few things Smurk remembers (stored in UserDefaults).
enum Settings {
    static let saveFolder = "saveFolder"
    static let format = "format"
    static let quality = "quality"
    static let audioFormat = "audioFormat"
    static let moreAudioFormats = "moreAudioFormats"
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

/// Preferred video quality (Settings). Each video preselects the best quality it has up to this;
/// playlists, whose streams aren't known ahead, use it as a limit.
nonisolated enum Quality: String, CaseIterable, Identifiable {
    case best, p4320, p2160, p1440, p1080, p720, p480, p360

    var id: String { rawValue }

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

    var limit: VideoChoice { VideoChoice(tier: height, resolution: height, isLimit: true) }
    var label: String { limit.label }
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

    var codecName: String {
        switch self {
        case .mp3: "MP3"
        case .m4a: "AAC"
        case .opus: "Opus"
        case .flac: "FLAC"
        case .alac: "ALAC"
        case .wav: "WAV"
        case .original: "Original"
        }
    }

    /// Choices for the preferred audio in Settings.
    static func preferences(moreFormats: Bool) -> [AudioFormat] {
        moreFormats ? [.original, .mp3, .m4a, .opus, .flac, .alac, .wav] : [.original, .mp3]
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
