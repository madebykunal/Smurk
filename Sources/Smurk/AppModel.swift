import AppKit
import Foundation
import Observation

/// What Smurk found at a link.
struct MediaInfo: Equatable {
    enum Kind: Equatable {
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
    var fetchedAt = Date.now

    static func kind(of url: URL) -> Kind {
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let list = query.first { $0.name == "list" }?.value ?? ""
        let hasVideo = query.contains { $0.name == "v" } || url.host()?.lowercased() == "youtu.be"
        guard !list.isEmpty else { return .single }
        // "RD…" lists are YouTube’s endless auto-generated mixes, not real playlists.
        if hasVideo { return list.hasPrefix("RD") ? .single : .videoInPlaylist }
        return .playlist
    }
}

@Observable
final class DownloadJob: Identifiable {
    enum State: Equatable {
        case starting
        case downloading
        case finishing
        case done
        case failed(String)
        case cancelled
    }

    let id = UUID()
    let url: String
    let format: Format
    let quality: Quality
    let isPlaylist: Bool
    let folder: URL
    var title: String
    var thumbnail: URL?
    /// Number of items in a playlist; 0 while unknown.
    var totalItems: Int

    var state: State = .starting
    var progress: Double = 0
    var currentItem = 1
    var eta: Int?
    var files: [URL] = []

    fileprivate var infoFile: URL?
    // Videos often arrive as separate picture + sound streams; progress covers both.
    fileprivate var streamCount = 1
    fileprivate var streamIndex = 0
    fileprivate var lastFraction = 0.0
    fileprivate var process: RunningProcess?

    var isActive: Bool { state == .starting || state == .downloading || state == .finishing }

    init(info: MediaInfo, format: Format, quality: Quality, wholePlaylist: Bool, folder: URL) {
        url = info.url
        self.format = format
        self.quality = quality
        self.folder = folder
        thumbnail = info.thumbnail
        isPlaylist = info.kind == .playlist || (info.kind == .videoInPlaylist && wholePlaylist)
        title = isPlaylist && info.kind == .videoInPlaylist ? "Playlist" : info.title
        totalItems = isPlaylist ? (info.itemCount ?? 0) : 1
        // Reuse the lookup only while its links are fresh.
        if !isPlaylist, info.isComplete, Date.now.timeIntervalSince(info.fetchedAt) < 30 * 60 {
            infoFile = info.infoFile
        }
    }
}

@Observable
final class AppModel {
    enum Lookup: Equatable {
        case idle
        case looking
        case found(MediaInfo)
        case failed(String)
    }

    let tools = ToolManager()
    let browser = BrowserWatcher()

    var link = ""
    var lookup: Lookup = .idle
    var jobs: [DownloadJob] = []
    var showingSettings = false
    var wholePlaylist = false

    var format: Format {
        didSet { UserDefaults.standard.set(format.rawValue, forKey: Settings.format) }
    }

    var quality: Quality {
        didSet { UserDefaults.standard.set(quality.rawValue, forKey: Settings.quality) }
    }

    private var lookupTask: Task<Void, Never>?
    private static let infoDir = ToolManager.cacheDir.appending(path: "info", directoryHint: .isDirectory)

    init() {
        let defaults = UserDefaults.standard
        format = Format(rawValue: defaults.string(forKey: Settings.format) ?? "") ?? .video
        quality = Quality(rawValue: defaults.string(forKey: Settings.quality) ?? "") ?? .p1080
        // Keep memory use small: a modest image cache for thumbnails.
        URLCache.shared = URLCache(memoryCapacity: 4 << 20, diskCapacity: 20 << 20)
        try? FileManager.default.removeItem(at: Self.infoDir)
        tools.downloadsRunning = { [weak self] in self?.hasActiveDownloads ?? false }
        Task { await tools.prepare() }
        Notifier.shared.setUp()
        #if DEBUG
        DebugSnapshot.runIfRequested(model: self)
        #endif
    }

    var hasActiveDownloads: Bool { jobs.contains { $0.isActive } }

    /// Overall progress of running downloads (for the menu bar), or nil when idle.
    var overallProgress: Double? {
        let active = jobs.filter(\.isActive)
        guard !active.isEmpty else { return nil }
        return active.map(\.progress).reduce(0, +) / Double(active.count)
    }

    // MARK: Finding videos

    func pasteAndLookUp() {
        guard let text = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else { return }
        link = text
        lookUp()
    }

    func useBrowserTab() {
        Task {
            guard let url = await browser.currentTabURL() else {
                lookup = .failed("Couldn’t read the link from \(browser.lastBrowser?.name ?? "your browser"). Copy it and paste it here instead.")
                return
            }
            link = url
            lookUp()
        }
    }

    func lookUp() {
        var text = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if !text.contains("://") { text = "https://" + text }
        guard let url = URL(string: text), url.host() != nil, ["http", "https"].contains(url.scheme?.lowercased()) else {
            lookup = .failed("That doesn’t look like a link. Copy the address of the page with the video.")
            return
        }

        lookupTask?.cancel()
        lookup = .looking
        wholePlaylist = false
        let kind = MediaInfo.kind(of: url)
        let target = text

        lookupTask = Task {
            // Both start at once: the quick preview usually lands in well under a second,
            // the full lookup (which confirms there’s a video) follows.
            async let preview = QuickPreview.fetch(url)
            async let full = Self.fetchInfo(for: target, kind: kind)

            var previewThumbnail: URL?
            if let p = await preview, !Task.isCancelled, lookup == .looking {
                previewThumbnail = p.thumbnail
                lookup = .found(MediaInfo(url: target, kind: kind, title: p.title, details: p.author ?? "",
                                          thumbnail: p.thumbnail, isComplete: false))
            }
            do {
                var info = try await full
                guard !Task.isCancelled else { return }
                info.thumbnail = previewThumbnail ?? info.thumbnail  // avoid a flicker
                lookup = .found(info)
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled else { return }
                lookup = .failed((error as? FriendlyError)?.message ?? "Something went wrong. Try again.")
            }
        }
    }

    func reset() {
        lookupTask?.cancel()
        link = ""
        lookup = .idle
    }

    private static func fetchInfo(for url: String, kind: MediaInfo.Kind) async throws -> MediaInfo {
        var args = commonArguments() + ["--dump-single-json", "--flat-playlist", "--no-warnings"]
        if kind != .playlist { args.append("--no-playlist") }
        let result = try await Shell.run(ToolManager.executable(.ytdlp), args + ["--", url], environment: ToolManager.environment)
        try Task.checkCancellation()
        guard result.status == 0,
              let line = result.output.split(separator: "\n").last,
              let json = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else {
            throw FriendlyError(ytdlpOutput: result.errors)
        }

        let entries = json["entries"] as? [[String: Any]] ?? []
        let title = (json["title"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "Untitled"
        let owner = json["uploader"] as? String ?? json["channel"] as? String ?? json["extractor_key"] as? String

        if (json["_type"] as? String) == "playlist" {
            let count = json["playlist_count"] as? Int ?? entries.count
            if count == 0 { throw FriendlyError(message: "This playlist is empty.") }
            let details = [owner, "\(count) \(count == 1 ? "item" : "items")"].compactMap { $0 }.joined(separator: " · ")
            return MediaInfo(url: url, kind: .playlist, title: title, details: details,
                             thumbnail: thumbnailURL(json) ?? entries.lazy.compactMap(thumbnailURL).first,
                             itemCount: count, isComplete: true)
        }

        // Save the full answer so the download can start without looking it up again.
        try? FileManager.default.createDirectory(at: infoDir, withIntermediateDirectories: true)
        let file = infoDir.appending(path: UUID().uuidString + ".json")
        let infoFile: URL? = (try? Data(line.utf8).write(to: file)) != nil ? file : nil

        let duration = (json["duration"] as? Double).map(formatDuration)
        let details = [owner, duration].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        return MediaInfo(url: url, kind: kind, title: title, details: details, thumbnail: thumbnailURL(json),
                         isComplete: true, infoFile: infoFile)
    }

    private static func thumbnailURL(_ json: [String: Any]) -> URL? {
        if let s = json["thumbnail"] as? String, let u = URL(string: s) { return u }
        if let thumbs = json["thumbnails"] as? [[String: Any]], let s = thumbs.last?["url"] as? String { return URL(string: s) }
        return nil
    }

    // MARK: Downloading

    func startDownload() {
        guard case .found(let info) = lookup else { return }
        let job = DownloadJob(info: info, format: format, quality: quality,
                              wholePlaylist: wholePlaylist, folder: Settings.saveFolderURL)
        jobs.insert(job, at: 0)
        reset()
        Task { await run(job) }
    }

    func cancel(_ job: DownloadJob) {
        job.state = .cancelled
        job.process?.stop()
        remove(job)
    }

    func retry(_ job: DownloadJob) {
        job.state = .starting
        job.progress = 0
        job.currentItem = 1
        job.files = []
        job.infoFile = nil
        Task { await run(job) }
    }

    func remove(_ job: DownloadJob) {
        jobs.removeAll { $0.id == job.id }
    }

    func reveal(_ job: DownloadJob) {
        if job.files.isEmpty {
            NSWorkspace.shared.open(job.folder)
        } else {
            NSWorkspace.shared.activateFileViewerSelecting(job.files)
        }
    }

    func open(_ job: DownloadJob) {
        if job.files.count == 1, let file = job.files.first {
            NSWorkspace.shared.open(file)
        } else {
            reveal(job)
        }
    }

    private func run(_ job: DownloadJob) async {
        Notifier.shared.requestPermission()

        var args = Self.commonArguments()
        args += ["--newline", "--progress", "--no-simulate", "--no-mtime", "--embed-metadata",
                 "--concurrent-fragments", "4",
                 "--paths", job.folder.path]
        args += ["--progress-template",
                 "download:SMURK-PROGRESS %(progress.downloaded_bytes)s %(progress.total_bytes)s %(progress.total_bytes_estimate)s %(progress.eta)s"]
        args += ["--print", "before_dl:SMURK-ITEM\t%(playlist_index|1)s\t%(n_entries|0)s\t%(format_id)s\t%(playlist_title|)s\t%(title)s"]
        args += ["--print", "post_process:SMURK-FINISHING"]
        args += ["--print", "after_move:SMURK-FILE %(filepath)s"]
        args += job.isPlaylist
            ? ["--ignore-errors", "-o", "%(playlist_title|Playlist).120B/%(playlist_index)03d - %(title).150B.%(ext)s"]
            : ["-o", "%(title).180B.%(ext)s"]

        switch job.format {
        case .video:
            args += ["-f", "bv*+ba/b", "-S", job.quality.sortOrder, "--merge-output-format", "mp4"]
        case .audio:
            args += ["-f", "ba/b", "-x", "--audio-format", "mp3", "--audio-quality", "0", "--embed-thumbnail"]
        }

        if let infoFile = job.infoFile, FileManager.default.fileExists(atPath: infoFile.path) {
            args += ["--load-info-json", infoFile.path]
        } else {
            args += [job.isPlaylist ? "--yes-playlist" : "--no-playlist", "--", job.url]
        }

        let process: RunningProcess
        do {
            process = try RunningProcess(ToolManager.executable(.ytdlp), args, environment: ToolManager.environment)
        } catch {
            job.state = .failed("Smurk couldn’t start the download. Try updating the tools in Settings.")
            return
        }
        job.process = process
        if job.state == .cancelled { process.stop() }

        var errorLines: [String] = []
        for await line in process.lines {
            handle(line, for: job, errors: &errorLines)
        }
        job.process = nil
        if let infoFile = job.infoFile { try? FileManager.default.removeItem(at: infoFile) }
        job.infoFile = nil
        defer { if !hasActiveDownloads { tools.downloadsFinished() } }

        if job.state == .cancelled { return }
        if process.exitCode == 0 || (job.isPlaylist && !job.files.isEmpty) {
            job.state = .done
            job.progress = 1
            Notifier.shared.downloaded(job)
            // No history: a finished download shows "Saved" briefly, then leaves the list.
            Task {
                try? await Task.sleep(for: .seconds(4))
                if job.state == .done { remove(job) }
            }
        } else {
            job.state = .failed(FriendlyError(ytdlpOutput: errorLines.joined(separator: "\n")).message)
        }
    }

    private func handle(_ line: OutputLine, for job: DownloadJob, errors: inout [String]) {
        let text = line.text
        if text.hasPrefix("SMURK-PROGRESS ") {
            let parts = text.split(separator: " ").map(String.init)
            guard parts.count >= 5, let done = Double(parts[1]) else { return }
            let total = Double(parts[2]) ?? Double(parts[3]) ?? 0
            guard total > 0 else { return }
            let fraction = min(done / total, 1)
            // A new stream started (e.g. sound after picture).
            if fraction + 0.2 < job.lastFraction, job.streamIndex + 1 < job.streamCount {
                job.streamIndex += 1
            }
            job.lastFraction = fraction
            job.eta = Int(parts[4])
            if job.state != .downloading { job.state = .downloading }
            let itemFraction = (Double(job.streamIndex) + fraction) / Double(job.streamCount)
            let items = Double(max(job.totalItems, job.currentItem, 1))
            job.progress = min((Double(job.currentItem - 1) + itemFraction) / items, 0.999)
        } else if text.hasPrefix("SMURK-ITEM\t") {
            let parts = text.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard parts.count >= 6 else { return }
            if job.isPlaylist {
                job.currentItem = Int(parts[1]) ?? job.currentItem
                if let n = Int(parts[2]), n > 0 { job.totalItems = n }
                if job.title == "Playlist", !parts[4].isEmpty { job.title = parts[4] }
            }
            job.streamCount = max(parts[3].split(separator: "+").count, 1)
            job.streamIndex = 0
            job.lastFraction = 0
            job.state = .downloading
        } else if text == "SMURK-FINISHING" {
            job.state = .finishing
        } else if text.hasPrefix("SMURK-FILE ") {
            job.files.append(URL(filePath: String(text.dropFirst("SMURK-FILE ".count))))
            if job.isPlaylist, job.totalItems > 0 {
                job.progress = Double(job.currentItem) / Double(job.totalItems)
            }
        } else if line.isError, text.hasPrefix("ERROR") {
            errors.append(text)
        }
    }

    static func commonArguments() -> [String] {
        var args = [
            "--ignore-config",
            "--no-color",
            "--ffmpeg-location", ToolManager.folder(.ffmpeg).path,
            "--no-js-runtimes", "--js-runtimes", "deno:\(ToolManager.executable(.deno).path)",
            "--cache-dir", ToolManager.cacheDir.appending(path: "yt-dlp").path,
        ]
        if let source = LoginSource(rawValue: UserDefaults.standard.string(forKey: Settings.loginsFrom) ?? ""),
           let value = source.ytdlpValue {
            args += ["--cookies-from-browser", value]
        }
        return args
    }
}

// MARK: - Friendly errors

struct FriendlyError: Error {
    let message: String

    init(message: String) { self.message = message }

    /// Turns yt-dlp’s technical errors into plain language.
    init(ytdlpOutput: String) {
        let errorLines = ytdlpOutput.split(separator: "\n").filter { $0.contains("ERROR") }
        let text = (errorLines.isEmpty ? ytdlpOutput : errorLines.joined(separator: "\n")).lowercased()
        let rules: [(needles: [String], message: String)] = [
            (["unsupported url"], "Smurk couldn’t find a video on this page."),
            (["private video", "this video is private"], "This video is private."),
            (["confirm your age", "age-restricted", "inappropriate for some users"],
             "This video is age-restricted. Turn on “Use sign-ins from” in Settings and try again."),
            (["not a bot", "sign in to confirm", "login required", "log in", "logged-in", "requires authentication", "cookies"],
             "This site wants you to be signed in. Pick your browser under “Use sign-ins from” in Settings."),
            (["video unavailable", "has been removed", "no longer available", "does not exist", "http error 404", "not found"],
             "This video isn’t available anymore."),
            (["not available in your country", "geo restrict", "geo-restrict"], "This video isn’t available in your country."),
            (["members-only", "join this channel", "premium", "subscriber"], "This video is only for paying members."),
            (["live event will begin", "premieres in", "is upcoming"], "This video hasn’t started yet."),
            (["unable to download webpage", "nodename nor servname", "timed out", "connection", "network is unreachable", "getaddrinfo"],
             "Couldn’t reach the site. Check your internet connection."),
            (["requested format is not available", "no video formats"], "No downloadable video was found at this link."),
            (["drm"], "This video is copy-protected and can’t be downloaded."),
            (["no space left"], "Your Mac is out of storage space."),
            (["permission denied", "operation not permitted"], "Smurk isn’t allowed to save to that folder. Pick another folder in Settings."),
            (["http error 403"], "The site refused the download. Try updating the tools in Settings."),
        ]
        for rule in rules where rule.needles.contains(where: text.contains) {
            message = rule.message
            return
        }
        message = "Something went wrong with this link. Try updating the tools in Settings, then try again."
    }
}

// MARK: - Formatting

func formatDuration(_ seconds: Double) -> String {
    let s = Int(seconds.rounded())
    let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
}

func formatTimeLeft(_ seconds: Int?) -> String? {
    guard let seconds, seconds >= 0 else { return nil }
    switch seconds {
    case ..<10: return "a few seconds left"
    case ..<60: return "under a minute left"
    case ..<3600: return "about \(Int((Double(seconds) / 60).rounded())) min left"
    default: return "about \(seconds / 3600) hr \((seconds % 3600) / 60) min left"
    }
}

func formatLastChecked(_ date: Date?) -> String {
    guard let date else { return "Not checked yet" }
    let minutes = Int(Date.now.timeIntervalSince(date) / 60)
    switch minutes {
    case ..<2: return "Checked just now"
    case ..<60: return "Checked \(minutes) min ago"
    case ..<(24 * 60): return "Checked \(minutes / 60) hr ago"
    default: return "Checked \(minutes / (24 * 60)) days ago"
    }
}
