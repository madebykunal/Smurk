import Foundation

/// Keys for the few things Smurk remembers (stored in UserDefaults).
enum Settings {
    static let saveFolder = "saveFolder"
    static let format = "format"
    static let quality = "quality"
    static let loginsFrom = "loginsFrom"
    static let autoUpdate = "autoUpdate"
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
    var label: String { self == .video ? "Video" : "Audio (MP3)" }
}

nonisolated enum Quality: String, CaseIterable, Identifiable {
    case best, p1080, p720, p480

    var id: String { rawValue }

    var label: String {
        switch self {
        case .best: "Best available"
        case .p1080: "Full HD (1080p)"
        case .p720: "HD (720p)"
        case .p480: "Small (480p)"
        }
    }

    /// yt-dlp format sorting: highest resolution up to the limit, preferring
    /// H.264 + AAC so files play everywhere on a Mac (QuickTime, Photos, iMovie…).
    var sortOrder: String {
        switch self {
        case .best: "res,vcodec:h264,acodec:m4a"
        case .p1080: "res:1080,vcodec:h264,acodec:m4a"
        case .p720: "res:720,vcodec:h264,acodec:m4a"
        case .p480: "res:480,vcodec:h264,acodec:m4a"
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
