import Foundation

/// One entry in a video's Quality menu: a resolution (and frame rate) the video really has.
/// Up to 1080p downloads are H.264 + AAC in MP4 (plays everywhere); above 1080p they keep
/// the best streams untouched (AV1/VP9 + Opus) in MKV.
nonisolated struct VideoChoice: Hashable, Identifiable {
    /// Standard height class: 4320, 2160, 1440, 1080, 720…; nil means "best available".
    var tier: Int?
    /// The real resolution (shorter side) of the largest stream in this class; used to pick it.
    var resolution: Int?
    var fps: Int?
    var isHDR = false
    /// For playlists and preferences, where the exact streams aren't known: "Up to 4K".
    var isLimit = false

    var id: String { "\(tier ?? 0)-\(fps ?? 0)-\(isLimit)" }
    var isHighRes: Bool { (tier ?? Int.max) > 1080 }

    var label: String {
        guard let tier else { return "Highest Available" }
        let name = Self.name(tier)
        if isLimit { return "Up to \(name)" }
        return ([name] + [fps.map { "\($0)fps" }, isHDR ? "HDR" : nil].compactMap { $0 }).joined(separator: " · ")
    }

    static func name(_ tier: Int) -> String {
        switch tier {
        case 4320: "8K (4320p)"
        case 2160: "4K (2160p)"
        case 1440: "2K (1440p)"
        default: "\(tier)p"
        }
    }

    var arguments: [String] {
        var sort = [resolution.map { "res:\($0)" } ?? "res"]
        if let fps { sort.append("fps:\(fps)") }
        if isHighRes {
            // Best codec and best audio (usually Opus), nothing re-encoded.
            return ["-f", "bv*+ba/b", "-S", sort.joined(separator: ","), "--merge-output-format", "mkv"]
        }
        sort += ["vcodec:h264", "acodec:m4a"]
        return ["-f", "bv*+ba/b", "-S", sort.joined(separator: ","), "--merge-output-format", "mp4"]
    }

    // MARK: Building the menu from yt-dlp's format list

    private static let tiers = [4320, 2160, 1440, 1080, 720, 480, 360, 240, 144]
    private static let longSides = [7680, 3840, 2560, 1920, 1280, 854, 640, 426, 256]

    /// The height class of a stream, judged by both sides so wide (1920×800) and
    /// vertical (1080×1920) videos land where people expect.
    static func tier(width: Int?, height: Int) -> Int {
        let short = min(width ?? height, height), long = max(width ?? height, height)
        let byShort = tiers.first { short >= $0 - 8 } ?? 144
        let byLong = zip(tiers, longSides).first { long >= $0.1 - 16 }?.0 ?? 144
        return max(byShort, byLong)
    }

    /// Every resolution + frame rate the video has, highest first.
    static func options(from formats: [[String: Any]]) -> [VideoChoice] {
        var found: [String: VideoChoice] = [:]
        for f in formats {
            guard let vcodec = f["vcodec"] as? String, vcodec != "none",
                  f["has_drm"] as? Bool != true,
                  let height = f["height"] as? Int, height > 0 else { continue }
            let width = f["width"] as? Int
            let tier = tier(width: width, height: height)
            let fps = (f["fps"] as? Double).map { Int($0.rounded()) }
            let res = min(width ?? height, height)
            let hdr = (f["dynamic_range"] as? String).map { $0 != "SDR" } ?? false
            let key = "\(tier)-\(fps ?? 0)"
            var choice = found[key] ?? VideoChoice(tier: tier, resolution: res, fps: fps)
            choice.resolution = max(choice.resolution ?? 0, res)
            // Only above 1080p is the best (possibly HDR) stream kept; below, H.264 (SDR) is used.
            if hdr && tier > 1080 { choice.isHDR = true }
            found[key] = choice
        }
        return found.values.sorted { ($0.tier ?? 0, $0.fps ?? 0) > ($1.tier ?? 0, $1.fps ?? 0) }
    }

    /// "Up to …" choices, used for playlists (whose streams aren't known ahead).
    static let limits: [VideoChoice] = Quality.allCases.map(\.limit)

    /// The option closest to a preference: the best one at or below it.
    static func preferred(_ preference: Quality, in options: [VideoChoice]) -> VideoChoice? {
        guard let max = preference.height else { return options.first }
        return options.first { ($0.tier ?? 0) <= max } ?? options.last
    }
}

/// One entry in a video's Audio menu: a real track (copied as is) or a conversion.
nonisolated struct AudioChoice: Hashable, Identifiable {
    var format: AudioFormat
    var kbps: Int?
    var isOriginal: Bool

    var id: String { "\(format.rawValue)-\(isOriginal)" }

    var label: String {
        guard isOriginal else { return "\(format.codecName) (Converted)" }
        let name = format == .original ? "Original Audio" : format.codecName
        return [name, kbps.map { "\($0) kbps" }].compactMap { $0 }.joined(separator: " · ")
    }

    /// The tracks a video really has, best first (one per codec: Opus, AAC, MP3).
    static func tracks(from formats: [[String: Any]]) -> [AudioChoice] {
        var found: [AudioFormat: AudioChoice] = [:]
        var hasAudio = false
        for f in formats {
            guard let acodec = f["acodec"] as? String, acodec != "none", f["has_drm"] as? Bool != true else { continue }
            hasAudio = true
            guard (f["vcodec"] as? String) == "none" else { continue }   // audio-only streams
            // Tracks that can be saved exactly as they are. Others (e.g. Dolby surround) would be
            // converted anyway, which the MP3 and conversion options already cover.
            let format: AudioFormat
            if acodec.hasPrefix("opus") { format = .opus }
            else if acodec.hasPrefix("mp4a") || acodec.hasPrefix("aac") { format = .m4a }
            else if acodec.hasPrefix("mp3") { format = .mp3 }
            else { continue }
            let kbps = (f["abr"] as? Double ?? f["tbr"] as? Double).map { Int($0.rounded()) }
            var choice = found[format] ?? AudioChoice(format: format, kbps: kbps, isOriginal: true)
            if let kbps, kbps > choice.kbps ?? 0 { choice.kbps = kbps }
            found[format] = choice
        }
        if found.isEmpty && hasAudio { return [AudioChoice(format: .original, isOriginal: true)] }
        return found.values.sorted { ($0.kbps ?? 0) > ($1.kbps ?? 0) }
    }

    /// The video's own tracks, then MP3, then (when turned on in Settings) the other conversions.
    static func menu(tracks: [AudioChoice], moreFormats: Bool) -> [AudioChoice] {
        let originals = tracks.isEmpty ? [AudioChoice(format: .original, isOriginal: true)] : tracks
        var conversions: [AudioFormat] = [.mp3]
        if moreFormats { conversions += [.m4a, .opus, .flac, .alac, .wav] }
        let have = Set(originals.map(\.format))
        return originals + conversions.filter { !have.contains($0) }.map { AudioChoice(format: $0, isOriginal: false) }
    }

    /// The option closest to a preference.
    static func preferred(_ preference: AudioFormat, in options: [AudioChoice]) -> AudioChoice? {
        if preference == .original { return options.first { $0.isOriginal } ?? options.first }
        return options.first { $0.format == preference } ?? options.first
    }
}
