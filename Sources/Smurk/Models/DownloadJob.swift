import Foundation
import Observation

/// One download (a single video, or a whole playlist) and its progress.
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
    let video: VideoChoice
    let audio: AudioChoice
    let isPlaylist: Bool
    let folder: URL
    var title: String
    let thumbnail: URL?
    /// Number of items in a playlist; 0 while unknown.
    var totalItems: Int

    var state: State = .starting
    var progress: Double = 0
    var currentItem = 1
    var eta: Int?
    var files: [URL] = []

    /// yt-dlp’s saved lookup, reused so the download starts right away.
    @ObservationIgnored var infoFile: URL?
    @ObservationIgnored var process: RunningProcess?
    // Videos often arrive as separate picture + sound streams; progress covers both.
    @ObservationIgnored private var streamCount = 1
    @ObservationIgnored private var streamIndex = 0
    @ObservationIgnored private var lastFraction = 0.0

    var isActive: Bool { state == .starting || state == .downloading || state == .finishing }

    init(info: MediaInfo, format: Format, video: VideoChoice = Quality.best.limit,
         audio: AudioChoice = AudioChoice(format: .mp3, isOriginal: false), wholePlaylist: Bool, folder: URL) {
        url = info.url
        self.format = format
        self.video = video
        self.audio = audio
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

    func restart() {
        state = .starting
        progress = 0
        currentItem = 1
        files = []
        infoFile = nil
    }

    // MARK: Reading yt-dlp’s output (see YTDLP.downloadArguments for the markers)

    /// Updates the job from one line of output. Returns error lines so they can be explained later.
    func apply(_ line: OutputLine) -> String? {
        let text = line.text
        if text.hasPrefix(YTDLP.progressMarker) {
            applyProgress(text.dropFirst(YTDLP.progressMarker.count).split(separator: " "))
        } else if text.hasPrefix(YTDLP.itemMarker) {
            let parts = text.split(separator: "\t", omittingEmptySubsequences: false)
            guard parts.count >= 6 else { return nil }
            if isPlaylist {
                currentItem = Int(parts[1]) ?? currentItem
                if let n = Int(parts[2]), n > 0, n != totalItems { totalItems = n }
                if title == "Playlist", !parts[4].isEmpty { title = String(parts[4]) }
            }
            streamCount = max(parts[3].split(separator: "+").count, 1)
            streamIndex = 0
            lastFraction = 0
            if state != .downloading { state = .downloading }
        } else if text == YTDLP.finishingMarker {
            state = .finishing
        } else if text.hasPrefix(YTDLP.fileMarker) {
            files.append(URL(filePath: String(text.dropFirst(YTDLP.fileMarker.count))))
            if isPlaylist, totalItems > 0 { progress = Double(currentItem) / Double(totalItems) }
        } else if line.isError, text.hasPrefix("ERROR") {
            return text
        }
        return nil
    }

    /// Fields: downloaded bytes, total bytes, estimated total bytes, seconds left.
    private func applyProgress(_ parts: [Substring]) {
        guard parts.count >= 4, let done = Double(parts[0]) else { return }
        let total = Double(parts[1]) ?? Double(parts[2]) ?? 0
        guard total > 0 else { return }
        let fraction = min(done / total, 1)
        // A new stream started (e.g. sound after picture).
        if fraction + 0.2 < lastFraction, streamIndex + 1 < streamCount { streamIndex += 1 }
        lastFraction = fraction

        if state != .downloading { state = .downloading }
        let newETA = Int(parts[3])
        if newETA != eta { eta = newETA }
        let itemFraction = (Double(streamIndex) + fraction) / Double(streamCount)
        let items = Double(max(totalItems, currentItem, 1))
        let newProgress = min((Double(currentItem - 1) + itemFraction) / items, 0.999)
        // yt-dlp reports many times a second; only redraw for visible changes.
        if abs(newProgress - progress) >= 0.002 { progress = newProgress }
    }
}
