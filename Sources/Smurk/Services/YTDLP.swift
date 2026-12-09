import Foundation

/// Everything Smurk asks yt-dlp to do: look up a link, and download it.
nonisolated enum YTDLP {
    // Markers Smurk asks yt-dlp to print, so progress can be read reliably.
    static let progressMarker = "SMURK-PROGRESS "
    static let itemMarker = "SMURK-ITEM\t"
    static let finishingMarker = "SMURK-FINISHING"
    static let fileMarker = "SMURK-FILE "

    private static let infoDir = ToolManager.cacheDir.appending(path: "info", directoryHint: .isDirectory)

    /// Lookups saved by an earlier run are useless now (their links expire).
    static func clearSavedLookups() {
        try? FileManager.default.removeItem(at: infoDir)
    }

    // MARK: Looking up a link

    static func lookUp(_ url: String, kind: MediaInfo.Kind, settings: Arguments) async throws -> MediaInfo {
        var args = settings.common + ["--dump-single-json", "--flat-playlist", "--no-warnings"]
        if kind != .playlist { args.append("--no-playlist") }
        let result = try await Shell.run(settings.ytdlp, args + ["--", url], environment: settings.environment)
        try Task.checkCancellation()
        guard result.status == 0,
              let line = result.output.split(separator: "\n").last,
              let json = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else {
            throw FriendlyError(ytdlpOutput: result.errors)
        }

        let title = (json["title"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "Untitled"
        let owner = json["uploader"] as? String ?? json["channel"] as? String ?? json["extractor_key"] as? String

        if json["_type"] as? String == "playlist" {
            let entries = json["entries"] as? [[String: Any]] ?? []
            let count = json["playlist_count"] as? Int ?? entries.count
            if count == 0 { throw FriendlyError(message: "This playlist is empty.") }
            let details = [owner, "\(count) \(count == 1 ? "item" : "items")"].compactMap { $0 }.joined(separator: " · ")
            return MediaInfo(url: url, kind: .playlist, title: title, details: details,
                             thumbnail: thumbnailURL(json) ?? entries.lazy.compactMap(thumbnailURL).first,
                             itemCount: count, isComplete: true)
        }

        // Save the full answer so the download can start without looking it up again.
        // It can hold the site's sign-in cookies, so only you can read it.
        let fm = FileManager.default
        try? fm.createDirectory(at: infoDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let file = infoDir.appending(path: UUID().uuidString + ".json")
        let infoFile: URL? = fm.createFile(atPath: file.path, contents: Data(line.utf8),
                                           attributes: [.posixPermissions: 0o600]) ? file : nil

        let duration = (json["duration"] as? Double).map(formatDuration)
        let details = [owner, duration].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        let formats = json["formats"] as? [[String: Any]] ?? [json]
        return MediaInfo(url: url, kind: kind, title: title, details: details, thumbnail: thumbnailURL(json),
                         isComplete: true, infoFile: infoFile,
                         videoOptions: VideoChoice.options(from: formats),
                         audioTracks: AudioChoice.tracks(from: formats))
    }

    /// Picks a small picture (about 480 px wide) rather than the full-size one; it's only shown tiny.
    private static func thumbnailURL(_ json: [String: Any]) -> URL? {
        let thumbs = (json["thumbnails"] as? [[String: Any]] ?? []).filter {
            ($0["url"] as? String)?.hasPrefix("http") == true
        }
        let sized = thumbs.compactMap { t in (t["width"] as? Int).map { (width: $0, url: t["url"] as! String) } }
        if let pick = sized.filter({ $0.width >= 320 }).min(by: { $0.width < $1.width }) {
            return URL(string: pick.url)
        }
        if let s = json["thumbnail"] as? String ?? thumbs.last?["url"] as? String { return URL(string: s) }
        return nil
    }

    // MARK: Downloading

    @MainActor static func downloadArguments(for job: DownloadJob, settings: Arguments) -> [String] {
        var args = settings.common + [
            "--newline", "--progress", "--no-simulate", "--no-mtime", "--embed-metadata",
            "--concurrent-fragments", "4",
            "--paths", job.folder.path,
            "--progress-template",
            "download:\(progressMarker)%(progress.downloaded_bytes)s %(progress.total_bytes)s %(progress.total_bytes_estimate)s %(progress.eta)s",
            "--print", "before_dl:\(itemMarker)%(playlist_index|1)s\t%(n_entries|0)s\t%(format_id)s\t%(playlist_title|)s\t%(title)s",
            "--print", "post_process:\(finishingMarker)",
            "--print", "after_move:\(fileMarker)%(filepath)s",
        ]
        args += job.isPlaylist
            ? ["--ignore-errors", "-o", "%(playlist_title|Playlist).120B/%(playlist_index)03d - %(title).150B.%(ext)s"]
            : ["-o", "%(title).180B.%(ext)s"]

        switch job.format {
        case .video:
            args += job.video.arguments
        case .audio:
            args += job.audio.format.arguments
        }

        if let infoFile = job.infoFile, FileManager.default.fileExists(atPath: infoFile.path) {
            args += ["--load-info-json", infoFile.path]
        } else {
            args += [job.isPlaylist ? "--yes-playlist" : "--no-playlist", "--", job.url]
        }
        return args
    }

    // MARK: Shared settings

    /// The tool locations and user settings every yt-dlp run needs (gathered on the main thread).
    struct Arguments: Sendable {
        let ytdlp: URL
        let common: [String]
        let environment: [String: String]

        @MainActor static var current: Arguments {
            var common = [
                "--ignore-config",
                "--no-color",
                "--ffmpeg-location", ToolManager.folder(.ffmpeg).path,
                "--no-js-runtimes", "--js-runtimes", "quickjs:\(ToolManager.javascriptRunner.path)",
                "--cache-dir", ToolManager.cacheDir.appending(path: "yt-dlp").path,
            ]
            if let browser = LoginSource.current.browser {
                common += ["--cookies-from-browser", browser]
            }
            return Arguments(ytdlp: ToolManager.executable(.ytdlp), common: common, environment: ToolManager.environment)
        }
    }
}
