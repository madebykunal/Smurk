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
                                 isComplete: true)
            var shown = info
            shown.videoOptions = VideoChoice.options(from: [
                ["vcodec": "vp09", "width": 3840, "height": 2160, "fps": 60.0, "dynamic_range": "HDR10"],
                ["vcodec": "avc1", "width": 1920, "height": 1080, "fps": 60.0],
                ["vcodec": "avc1", "width": 1920, "height": 1080, "fps": 30.0],
                ["vcodec": "avc1", "width": 1280, "height": 720, "fps": 30.0],
            ])
            shown.audioTracks = AudioChoice.tracks(from: [
                ["vcodec": "none", "acodec": "opus", "abr": 160.2],
                ["vcodec": "none", "acodec": "mp4a.40.2", "abr": 129.5],
            ])
            print("VIDEO:", model.videoOptions(for: shown).map(\.label), "→", model.video(for: shown).label)
            print("AUDIO:", model.audioOptions(for: shown).map(\.label), "→", model.audio(for: shown).label)
            model.lookup = .found(shown)
            let a = DownloadJob(info: info, format: .video, wholePlaylist: false, folder: .downloadsDirectory)
            a.state = .downloading; a.progress = 0.42; a.eta = 95
            var pl = info; pl.title = "Lo-fi beats to study to"; pl.kind = .playlist; pl.itemCount = 24
            let b = DownloadJob(info: pl, format: .audio, wholePlaylist: true, folder: .downloadsDirectory)
            b.state = .downloading; b.progress = 0.3; b.currentItem = 8; b.eta = 12
            let c = DownloadJob(info: info, format: .audio, wholePlaylist: false, folder: .downloadsDirectory)
            c.state = .done; c.title = "Me at the zoo"
            let d = DownloadJob(info: info, format: .video, wholePlaylist: false, folder: .downloadsDirectory)
            d.state = .failed("This video is private."); d.title = "Secret video"
            model.jobs = [a, b, c, d]
            try? await Task.sleep(for: .seconds(3))
            snapshot(MainView().frame(width: panelWidth), model: model, to: "\(folder)/main.png")
            model.format = .audio
            snapshot(MainView().frame(width: panelWidth), model: model, to: "\(folder)/main-audio.png")
            model.jobs = []
            model.lookup = .idle
            await model.tools.checkForUpdates()
            // The real Settings window, one per tab, title bar included.
            for tab in SettingsTab.allCases {
                let settings = SettingsWindowController(model: model)
                settings.show(tab: tab)
                try? await Task.sleep(for: .seconds(1.5))
                try? settings.snapshot()?.representation(using: .png, properties: [:])?
                    .write(to: URL(filePath: "\(folder)/window-\(tab.rawValue).png"))
                settings.close()
            }
            NSApp.terminate(nil)
        }
    }

    /// Drives a real lookup + download through the app model and logs every state change.
    private static func endToEnd(model: AppModel, url: String) async {
        let env = ProcessInfo.processInfo.environment
        model.format = env["SMURK_TEST_AUDIO"] != nil ? .audio : .video
        model.audioFormat = AudioFormat(rawValue: env["SMURK_TEST_AUDIO"] ?? "") ?? .mp3
        model.quality = Quality(rawValue: env["SMURK_TEST_QUALITY"] ?? "") ?? .p480
        if let folder = env["SMURK_TEST_FOLDER"] { model.saveFolder = URL(filePath: folder, directoryHint: .isDirectory) }
        model.link = url
        let start = Date.now
        model.lookUp()
        var sawPreview = false
        while true {
            if case .found(let info) = model.lookup {
                if !info.isComplete, !sawPreview { sawPreview = true; print(String(format: "PREVIEW after %.2fs: %@", Date.now.timeIntervalSince(start), info.title)) }
                if info.isComplete {
                    print(String(format: "COMPLETE after %.2fs: %@ | %@ | kind %@", Date.now.timeIntervalSince(start), info.title, info.details, "\(info.kind)"))
                    print("VIDEO:", model.videoOptions(for: info).map(\.label), "→", model.video(for: info).label)
                    print("AUDIO:", model.audioOptions(for: info).map(\.label), "→", model.audio(for: info).label)
                    if env["SMURK_TEST_LIST_ONLY"] != nil { NSApp.terminate(nil); return }
                    break
                }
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
