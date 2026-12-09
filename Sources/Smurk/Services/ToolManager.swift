import AppKit
import CryptoKit
import Foundation
import Observation

nonisolated enum Tool: String, CaseIterable, Identifiable {
    case ytdlp = "yt-dlp"
    case ffmpeg

    var id: String { rawValue }

    var name: String {
        switch self {
        case .ytdlp: "yt-dlp"
        case .ffmpeg: "FFmpeg"
        }
    }

    /// Path of the main program inside the tool's folder.
    var executable: String {
        switch self {
        case .ytdlp: "yt-dlp_macos"
        case .ffmpeg: "ffmpeg"
        }
    }
}

/// Manages the helper programs. They run straight from inside Smurk.app (no copies);
/// newer versions downloaded with the Update button live in Application Support/Smurk/Updates.
@Observable
final class ToolManager {
    enum Status: Equatable {
        case unknown
        case checking
        case upToDate
        case available(String)
        case updating
        case failed(String)
    }

    private(set) var versions: [Tool: String] = [:]
    private(set) var status: [Tool: Status] = [:]
    private(set) var lastCheck: Date?

    var isBusy: Bool { status.values.contains { $0 == .checking || $0 == .updating } }
    var isUpdating: Bool { status.values.contains(.updating) }
    var hasUpdates: Bool { status.values.contains { if case .available = $0 { true } else { false } } }
    var hasFailures: Bool { status.values.contains { if case .failed = $0 { true } else { false } } }

    /// Lets the update job know whether downloads are running (updates wait for them).
    @ObservationIgnored var downloadsRunning: () -> Bool = { false }
    @ObservationIgnored private var updatePending = false
    @ObservationIgnored private var scheduler: NSBackgroundActivityScheduler?

    // MARK: Locations

    nonisolated static let supportDir = URL.applicationSupportDirectory.appending(path: "Smurk", directoryHint: .isDirectory)
    nonisolated static let updatesDir = supportDir.appending(path: "Updates", directoryHint: .isDirectory)
    nonisolated static let cacheDir = URL.cachesDirectory.appending(path: "app.smurk.Smurk", directoryHint: .isDirectory)
    nonisolated static let bundledDir = Bundle.main.resourceURL!.appending(path: "Tools", directoryHint: .isDirectory)

    /// The folder a tool runs from: an installed update if there is one, otherwise the built-in copy.
    nonisolated static func folder(_ tool: Tool) -> URL {
        let updated = updatesDir.appending(path: tool.rawValue, directoryHint: .isDirectory)
        if FileManager.default.isExecutableFile(atPath: updated.appending(path: tool.executable).path) {
            return updated
        }
        return bundledDir.appending(path: tool.rawValue, directoryHint: .isDirectory)
    }

    nonisolated static func executable(_ tool: Tool) -> URL { folder(tool).appending(path: tool.executable) }

    /// Runs yt-dlp's YouTube challenge solver on macOS's own JavaScript engine (Sources/JSRunner).
    /// It's part of Smurk and macOS keeps the engine current, so it has no updates of its own.
    nonisolated static let javascriptRunner = bundledDir.appending(path: "javascript/qjs")

    /// Only what the tools need. Variables that change how programs load code
    /// (DYLD_*, PYTHON*, …) are not passed on.
    nonisolated static var environment: [String: String] {
        let inherited = ProcessInfo.processInfo.environment
        var env: [String: String] = [:]
        for key in ["HOME", "USER", "LOGNAME", "TMPDIR", "LANG", "LC_ALL", "LC_CTYPE", "TZ"] {
            if let value = inherited[key] { env[key] = value }
        }
        if env["LANG"] == nil && env["LC_ALL"] == nil { env["LANG"] = "en_US.UTF-8" }
        env["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin"
        env["PYTHONUNBUFFERED"] = "1"
        return env
    }

    @ObservationIgnored private let fm = FileManager.default
    @ObservationIgnored private let defaults = UserDefaults.standard
    private static let latestKey = "latestToolVersions"

    // MARK: Setup

    func prepare() async {
        lastCheck = defaults.object(forKey: Settings.lastUpdateCheck) as? Date
        removeLeftovers()
        // Also "warms up" each tool so the first real download starts quickly.
        await refreshVersions()
        await discardOutdatedUpdates()
        // Updates installed by earlier versions of Smurk may be unslimmed or hold their own copy of
        // every file; this is quick when there's nothing to do.
        let ytdlpUpdate = Self.updatesDir.appending(path: Tool.ytdlp.rawValue, directoryHint: .isDirectory)
        if fm.fileExists(atPath: ytdlpUpdate.path) {
            let builtIn = Self.bundledDir.appending(path: Tool.ytdlp.rawValue, directoryHint: .isDirectory)
            try? await Task.detached(priority: .background) {
                try Slimmer.slim(ytdlpUpdate)
                Slimmer.shareUnchanged(ytdlpUpdate, with: builtIn)
            }.value
        }
        restoreStatus()
        scheduleDailyCheck()
    }

    func refreshVersions() async {
        await withTaskGroup(of: (Tool, String?).self) { group in
            for tool in Tool.allCases {
                group.addTask { (tool, await Self.version(of: Self.executable(tool), tool: tool)) }
            }
            for await (tool, version) in group { versions[tool] = version }
        }
    }

    /// If a newer Smurk ships newer tools than a previously downloaded update, drop the update.
    private func discardOutdatedUpdates() async {
        for tool in Tool.allCases {
            let updated = Self.updatesDir.appending(path: tool.rawValue)
            guard fm.fileExists(atPath: updated.path) else { continue }
            let bundled = await Self.version(of: Self.bundledDir.appending(path: "\(tool.rawValue)/\(tool.executable)"), tool: tool)
            if let bundled, let current = versions[tool], !isNewer(current, than: bundled) {
                try? fm.removeItem(at: updated)
                versions[tool] = bundled
            }
        }
    }

    nonisolated private static func version(of executable: URL, tool: Tool) async -> String? {
        let args = tool == .ffmpeg ? ["-version"] : ["--version"]
        guard let r = try? await Shell.run(executable, args, environment: environment), r.status == 0 else { return nil }
        let words = r.output.split(whereSeparator: \.isWhitespace)
        switch tool {
        case .ytdlp: return words.first.map(String.init)
        case .ffmpeg:  // "ffmpeg version 9.1-… Copyright …"
            guard words.count > 2 else { return nil }
            return String(words[2].split(separator: "-").first ?? words[2])
        }
    }

    // MARK: Daily check

    private func scheduleDailyCheck() {
        // macOS runs this about once a day, at a moment when the Mac isn't busy.
        let scheduler = NSBackgroundActivityScheduler(identifier: "app.smurk.Smurk.daily-update")
        scheduler.repeats = true
        scheduler.interval = 24 * 60 * 60
        scheduler.tolerance = 60 * 60
        scheduler.qualityOfService = .utility
        scheduler.schedule { [weak self] completion in
            Task { @MainActor in
                await self?.dailyCheckIfDue()
                completion(.finished)
            }
        }
        self.scheduler = scheduler
        Task { await dailyCheckIfDue() }  // catch up if the Mac was off or Smurk wasn't running
    }

    private func dailyCheckIfDue() async {
        if let lastCheck, Date.now.timeIntervalSince(lastCheck) < 23 * 60 * 60 { return }
        await checkForUpdates()
        if hasUpdates { await installAvailableUpdates() }
    }

    /// Called when downloads finish, in case an automatic update was waiting.
    func downloadsFinished() {
        guard updatePending else { return }
        Task { await installAvailableUpdates() }
    }

    // MARK: Updates

    /// Asks each tool's website for the newest version number (a few tiny requests).
    func checkForUpdates() async {
        await withTaskGroup(of: Void.self) { group in
            for tool in Tool.allCases where status[tool] != .updating {
                status[tool] = .checking
                group.addTask { await self.check(tool) }
            }
        }
        lastCheck = .now
        defaults.set(lastCheck, forKey: Settings.lastUpdateCheck)
    }

    private func check(_ tool: Tool) async {
        do {
            let latest = try await latestVersion(tool)
            var saved = defaults.dictionary(forKey: Self.latestKey) as? [String: String] ?? [:]
            saved[tool.rawValue] = latest
            defaults.set(saved, forKey: Self.latestKey)
            status[tool] = statusFor(tool, latest: latest)
        } catch {
            status[tool] = .failed("Couldn’t check. Are you online?")
        }
    }

    private func statusFor(_ tool: Tool, latest: String) -> Status {
        guard let current = versions[tool] else { return .available(latest) }
        return isNewer(latest, than: current) ? .available(latest) : .upToDate
    }

    /// Shows the result of the last check without going online.
    private func restoreStatus() {
        guard let saved = defaults.dictionary(forKey: Self.latestKey) as? [String: String] else { return }
        for tool in Tool.allCases {
            if let latest = saved[tool.rawValue] { status[tool] = statusFor(tool, latest: latest) }
        }
    }

    func installAvailableUpdates() async {
        if downloadsRunning() {
            updatePending = true
            return
        }
        updatePending = false
        for tool in Tool.allCases {
            if case .available = status[tool] { await update(tool) }
        }
    }

    func updateAll() async {
        await checkForUpdates()
        await installAvailableUpdates()
    }

    /// Checks one tool and installs a newer version if there is one.
    func checkAndUpdate(_ tool: Tool) async {
        status[tool] = .checking
        await check(tool)
        if case .available = status[tool] { await update(tool) }
    }

    func update(_ tool: Tool) async {
        guard !downloadsRunning() else { return }
        status[tool] = .updating
        do {
            let temp = try makeTempDir()
            defer { try? fm.removeItem(at: temp) }
            let staged = temp.appending(path: tool.rawValue, directoryHint: .isDirectory)

            // Download from the exact release that was checked, and make sure the file is the one
            // the release lists (its published SHA-256) before anything from it runs.
            let latest = try await latestVersion(tool)
            let (zipURL, sumsURL) = Self.downloadURLs(tool, version: latest)
            let zip = try await download(zipURL, into: temp)
            try await verify(zip, named: URL(string: zipURL)!.lastPathComponent, against: sumsURL)
            try await unzip(zip, to: staged)
            if tool == .ytdlp {
                // The download is for Intel and Apple Silicon with 4 copies of Python: 124 MB → about 46 MB,
                // and files Smurk already has (usually all but the yt-dlp program, ~10 MB) take no extra space.
                let builtIn = Self.bundledDir.appending(path: tool.rawValue, directoryHint: .isDirectory)
                try await Task.detached(priority: .utility) {
                    try Slimmer.slim(staged)
                    Slimmer.shareUnchanged(staged, with: builtIn)
                }.value
            }

            let binary = staged.appending(path: tool.executable)
            guard let newVersion = await Self.version(of: binary, tool: tool) else { throw CocoaError(.executableNotLoadable) }

            try fm.createDirectory(at: Self.updatesDir, withIntermediateDirectories: true)
            let destination = Self.updatesDir.appending(path: tool.rawValue, directoryHint: .isDirectory)
            if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) }
            try fm.moveItem(at: staged, to: destination)

            versions[tool] = newVersion
            status[tool] = .upToDate
        } catch {
            status[tool] = .failed("Update didn’t finish. Try again.")
        }
    }

    private func latestVersion(_ tool: Tool) async throws -> String {
        let version = try await fetchLatestVersion(tool)
        // Version numbers end up in download addresses: allow only plain ones.
        guard !version.isEmpty, version.count < 40,
              version.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") }) else {
            throw URLError(.badServerResponse)
        }
        return version
    }

    private func fetchLatestVersion(_ tool: Tool) async throws -> String {
        switch tool {
        case .ytdlp:
            // …/releases/latest redirects to …/releases/tag/<version>
            return try await finalURL(for: "https://github.com/yt-dlp/yt-dlp/releases/latest").lastPathComponent
        case .ffmpeg:
            let version = try await text(Self.slimFFmpeg + "version.txt")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !version.isEmpty, version.count < 20 else { throw URLError(.badServerResponse) }
            return version
        }
    }

    /// Where Smurk's GitHub workflow publishes the slim FFmpeg build.
    private static let slimFFmpeg = "https://github.com/madebykunal/Smurk/releases/download/ffmpeg/"

    /// The archive for a version, and the file listing its SHA-256.
    private static func downloadURLs(_ tool: Tool, version: String) -> (zip: String, sums: String) {
        switch tool {
        case .ytdlp:
            let base = "https://github.com/yt-dlp/yt-dlp/releases/download/\(version)/"
            return (base + "yt-dlp_macos.zip", base + "SHA2-256SUMS")
        case .ffmpeg:
            return (slimFFmpeg + "ffmpeg-macos-arm64.zip", slimFFmpeg + "ffmpeg-macos-arm64.zip.sha256")
        }
    }

    // MARK: Helpers

    /// Compares dotted version numbers like 2026.11.23 or 9.1.
    private func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }
        let y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }

    /// Some download servers fail now and then, so network steps are retried a few times.
    private func retrying<T>(_ attempts: Int = 4, _ operation: () async throws -> T) async throws -> T {
        var lastError: Error = URLError(.unknown)
        for attempt in 0..<attempts {
            do { return try await operation() } catch {
                lastError = error
                if attempt < attempts - 1 { try? await Task.sleep(for: .milliseconds(600 * (attempt + 1))) }
            }
        }
        throw lastError
    }

    private func finalURL(for string: String) async throws -> URL {
        try await retrying {
            var request = URLRequest(url: URL(string: string)!)
            request.httpMethod = "HEAD"
            request.timeoutInterval = 20
            let (_, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<400).contains(http.statusCode), let final = http.url else {
                throw URLError(.badServerResponse)
            }
            return final
        }
    }

    private func text(_ string: String) async throws -> String {
        try await retrying {
            var request = URLRequest(url: URL(string: string)!)
            request.timeoutInterval = 20
            request.cachePolicy = .reloadIgnoringLocalCacheData
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { throw URLError(.badServerResponse) }
            return String(decoding: data, as: UTF8.self)
        }
    }

    /// Checks the archive against the SHA-256 published next to it. Reads in small pieces,
    /// so a 120 MB archive doesn't need 120 MB of memory.
    private func verify(_ file: URL, named name: String, against sumsURL: String) async throws {
        // Lines look like "<hash>  <file name>" (yt-dlp lists all its files; the others list one).
        let line = try await text(sumsURL).split(whereSeparator: \.isNewline)
            .map { $0.split(whereSeparator: \.isWhitespace) }
            .first { $0.count == 2 && $0[1].trimmingPrefix("*") == name }
        guard let expected = line?.first?.lowercased(), expected.count == 64 else { throw URLError(.cannotParseResponse) }

        let actual = try await Task.detached(priority: .utility) { () throws -> String in
            let handle = try FileHandle(forReadingFrom: file)
            defer { try? handle.close() }
            var hasher = SHA256()
            while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
            return hasher.finalize().map { String(format: "%02x", $0) }.joined()
        }.value
        guard actual == expected else { throw CocoaError(.fileReadCorruptFile) }
    }

    private func download(_ string: String, into folder: URL) async throws -> URL {
        try await retrying {
            let (file, response) = try await URLSession.shared.download(from: URL(string: string)!)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                try? fm.removeItem(at: file)
                throw URLError(.badServerResponse)
            }
            let destination = folder.appending(path: UUID().uuidString + ".zip")
            try fm.moveItem(at: file, to: destination)
            return destination
        }
    }

    private func unzip(_ zip: URL, to folder: URL) async throws {
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let r = try await Shell.run(URL(filePath: "/usr/bin/ditto"), ["-x", "-k", zip.path, folder.path])
        guard r.status == 0 else { throw CocoaError(.fileReadCorruptFile) }
        try? fm.removeItem(at: zip)
    }

    /// Half-finished updates from a run that was quit midway, and Deno (Smurk 1.5 and earlier
    /// shipped it; macOS's own JavaScript engine does its job now).
    private func removeLeftovers() {
        let items = (try? fm.contentsOfDirectory(at: Self.cacheDir, includingPropertiesForKeys: nil)) ?? []
        for item in items where item.lastPathComponent.hasPrefix("update-") { try? fm.removeItem(at: item) }
        try? fm.removeItem(at: Self.updatesDir.appending(path: "deno", directoryHint: .isDirectory))
        try? fm.removeItem(at: Self.cacheDir.appending(path: "deno", directoryHint: .isDirectory))
        if var saved = defaults.dictionary(forKey: Self.latestKey), saved.removeValue(forKey: "deno") != nil {
            defaults.set(saved, forKey: Self.latestKey)
        }
    }

    private func makeTempDir() throws -> URL {
        let dir = Self.cacheDir.appending(path: "update-\(UUID().uuidString)", directoryHint: .isDirectory)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}
