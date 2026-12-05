#if DEBUG
import AppKit
import SwiftUI

/// Debug-only: renders the panel in a few states to PNG files (SMURK_SNAPSHOT=<folder>).
enum DebugSnapshot {
    static func runIfRequested(model: AppModel) {
        if let url = ProcessInfo.processInfo.environment["SMURK_TEST_URL"] {
            Task { await endToEnd(model: model, url: url) }
            return
        }
        guard let folder = ProcessInfo.processInfo.environment["SMURK_SNAPSHOT"] else { return }
        Task {
            try? await Task.sleep(for: .seconds(3))
            let info = MediaInfo(url: "https://www.youtube.com/watch?v=aqz-KE-bpKQ",
                                 kind: .videoInPlaylist,
                                 title: "Big Buck Bunny 60fps 4K - Official Blender Foundation Short Film",
                                 details: "Blender · 10:35",
                                 thumbnail: URL(string: "https://i.ytimg.com/vi/aqz-KE-bpKQ/hqdefault.jpg"),
                                 isComplete: false)
            model.lookup = .found(info)
            let a = DownloadJob(info: info, format: .video, quality: .p1080, wholePlaylist: false, folder: .downloadsDirectory)
            a.state = .downloading; a.progress = 0.42; a.eta = 95
            var pl = info; pl.title = "Lo-fi beats to study to"; pl.kind = .playlist; pl.itemCount = 24
            let b = DownloadJob(info: pl, format: .audio, quality: .best, wholePlaylist: true, folder: .downloadsDirectory)
            b.state = .downloading; b.progress = 0.3; b.currentItem = 8; b.eta = 12
            let c = DownloadJob(info: info, format: .audio, quality: .best, wholePlaylist: false, folder: .downloadsDirectory)
            c.state = .done; c.title = "Me at the zoo"
            let d = DownloadJob(info: info, format: .video, quality: .best, wholePlaylist: false, folder: .downloadsDirectory)
            d.state = .failed("This video is private."); d.title = "Secret video"
            model.jobs = [a, b, c, d]
            try? await Task.sleep(for: .seconds(3))
            snapshot(MainView().frame(width: panelWidth), model: model, to: "\(folder)/main.png")
            model.format = .audio
            snapshot(MainView().frame(width: panelWidth), model: model, to: "\(folder)/main-audio.png")
            model.jobs = []
            model.lookup = .idle
            await model.tools.checkForUpdates()
            for tab in SettingsTab.allCases {
                snapshot(SettingsView(tab: tab), model: model, to: "\(folder)/settings-\(tab.rawValue).png")
            }
            NSApp.terminate(nil)
        }
    }

    /// Drives a real lookup + download through the app model and logs every state change.
    private static func endToEnd(model: AppModel, url: String) async {
        let env = ProcessInfo.processInfo.environment
        model.format = env["SMURK_TEST_AUDIO"] != nil ? .audio : .video
        model.audioFormat = AudioFormat(rawValue: env["SMURK_TEST_AUDIO"] ?? "") ?? .mp3
        model.quality = .p480
        if let folder = env["SMURK_TEST_FOLDER"] { model.saveFolder = URL(filePath: folder, directoryHint: .isDirectory) }
        model.link = url
        let start = Date.now
        model.lookUp()
        var sawPreview = false
        while true {
            if case .found(let info) = model.lookup {
                if !info.isComplete, !sawPreview { sawPreview = true; print(String(format: "PREVIEW after %.2fs: %@", Date.now.timeIntervalSince(start), info.title)) }
                if info.isComplete { print(String(format: "COMPLETE after %.2fs: %@ | %@ | kind %@", Date.now.timeIntervalSince(start), info.title, info.details, "\(info.kind)")); break }
            }
            if case .failed(let m) = model.lookup { print("FAILED:", m); NSApp.terminate(nil); return }
            try? await Task.sleep(for: .milliseconds(20))
        }
        let dlStart = Date.now
        defer { print(String(format: "DOWNLOAD took %.2fs", Date.now.timeIntervalSince(dlStart))) }
        model.startDownload()
        guard let job = model.jobs.first else { return }
        var last = ""
        while true {
            let line = "\(job.state) \(Int(job.progress * 100))% item \(job.currentItem)/\(job.totalItems) eta \(job.eta ?? -1) menubar \(model.overallProgress.map { Int($0 * 100) } ?? -1)"
            if line != last { print(line); last = line }
            if !job.isActive { break }
            try? await Task.sleep(for: .milliseconds(100))
        }
        print("FILES:", job.files.map(\.path))
        NSApp.terminate(nil)
    }

    private static var window: NSWindow?

    private static func snapshot(_ view: some View, model: AppModel, to path: String) {
        let host = NSHostingView(rootView: view.fixedSize(horizontal: false, vertical: true)
            .background(Color(nsColor: .windowBackgroundColor)).environment(model))
        host.appearance = NSAppearance(named: ProcessInfo.processInfo.environment["SMURK_DARK"] != nil ? .darkAqua : .aqua)
        host.frame.size = host.fittingSize
        let win = window ?? NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        win.contentView = host
        win.setContentSize(host.fittingSize)
        win.backgroundColor = .windowBackgroundColor
        win.orderFront(nil)
        window = win
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: .now + 1.5)
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(filePath: path))
    }
}
#endif
