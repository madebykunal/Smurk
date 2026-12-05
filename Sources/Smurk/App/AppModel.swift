import AppKit
import Observation

/// The app’s state: the link being looked up and the downloads in progress.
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
    /// Only downloads that are running or need attention; finished ones leave on their own.
    var jobs: [DownloadJob] = []
    var wholePlaylist = false

    var format: Format {
        didSet { UserDefaults.standard.set(format.rawValue, forKey: Settings.format) }
    }

    var quality: Quality {
        didSet { UserDefaults.standard.set(quality.rawValue, forKey: Settings.quality) }
    }

    var audioFormat: AudioFormat {
        didSet { UserDefaults.standard.set(audioFormat.rawValue, forKey: Settings.audioFormat) }
    }

    /// Where downloads are saved. Observable, so every view showing it updates right away.
    var saveFolder: URL {
        didSet { UserDefaults.standard.set(saveFolder.path, forKey: Settings.saveFolder) }
    }

    /// Opens the Settings window (set up by the app delegate).
    @ObservationIgnored var openSettings: () -> Void = {}
    @ObservationIgnored private var lookupTask: Task<Void, Never>?

    init() {
        let defaults = UserDefaults.standard
        format = Format(rawValue: defaults.string(forKey: Settings.format) ?? "") ?? .video
        quality = Quality(rawValue: defaults.string(forKey: Settings.quality) ?? "") ?? .p1080
        audioFormat = AudioFormat(rawValue: defaults.string(forKey: Settings.audioFormat) ?? "") ?? .mp3
        saveFolder = Settings.saveFolderURL
        // Thumbnails are kept (small) by ThumbnailLoader, so nothing needs to be saved to disk.
        URLCache.shared = URLCache(memoryCapacity: 1 << 20, diskCapacity: 0)
        URLCache.shared.removeAllCachedResponses()   // what earlier versions saved
        YTDLP.clearSavedLookups()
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
        return active.reduce(0) { $0 + $1.progress } / Double(active.count)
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
        let arguments = YTDLP.Arguments.current

        lookupTask = Task {
            // Both start at once: the quick preview usually lands in well under a second,
            // the full lookup (which confirms there’s a video) follows.
            async let preview = QuickPreview.fetch(url)
            async let full = YTDLP.lookUp(target, kind: kind, settings: arguments)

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

    // MARK: Downloading

    func startDownload() {
        guard case .found(let info) = lookup else { return }
        let job = DownloadJob(info: info, format: format, quality: quality, audioFormat: audioFormat,
                              wholePlaylist: wholePlaylist, folder: saveFolder)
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
        job.restart()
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
        let arguments = YTDLP.Arguments.current

        let process: RunningProcess
        do {
            process = try RunningProcess(arguments.ytdlp, YTDLP.downloadArguments(for: job, settings: arguments),
                                         environment: arguments.environment, qos: .utility)
        } catch {
            job.state = .failed("Smurk couldn’t start the download. Try updating the tools in Settings.")
            return
        }
        job.process = process
        if job.state == .cancelled { process.stop() }

        var errors: [String] = []
        for await line in process.lines {
            if let error = job.apply(line) { errors.append(error) }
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
            job.state = .failed(FriendlyError(ytdlpOutput: errors.joined(separator: "\n")).message)
        }
    }
}
