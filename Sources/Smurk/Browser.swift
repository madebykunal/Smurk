import AppKit
import Observation

/// Remembers which browser you were using right before opening Smurk,
/// so Smurk can offer to grab the video from the page you’re looking at.
@Observable
final class BrowserWatcher {
    struct Browser: Equatable {
        let bundleID: String
        let name: String
        var isSafari: Bool { bundleID.hasPrefix("com.apple.Safari") }
    }

    private static let supported: [String: String] = [
        "com.apple.Safari": "Safari",
        "com.apple.SafariTechnologyPreview": "Safari",
        "com.google.Chrome": "Chrome",
        "com.google.Chrome.beta": "Chrome",
        "com.brave.Browser": "Brave",
        "com.microsoft.edgemac": "Edge",
        "company.thebrowser.Browser": "Arc",
        "com.vivaldi.Vivaldi": "Vivaldi",
        "org.chromium.Chromium": "Chromium",
        "com.operasoftware.Opera": "Opera",
    ]

    private(set) var lastBrowser: Browser?
    private var observer: NSObjectProtocol?

    init() {
        record(NSWorkspace.shared.frontmostApplication)
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let bundleID = app?.bundleIdentifier
            MainActor.assumeIsolated { self?.record(bundleID: bundleID) }
        }
    }

    private func record(_ app: NSRunningApplication?) {
        record(bundleID: app?.bundleIdentifier)
    }

    private func record(bundleID: String?) {
        guard let bundleID, bundleID != Bundle.main.bundleIdentifier else { return }
        lastBrowser = Self.supported[bundleID].map { Browser(bundleID: bundleID, name: $0) }
    }

    /// Reads the address of the front tab in the last-used browser.
    func currentTabURL() async -> String? {
        guard let browser = lastBrowser else { return nil }
        let source = browser.isSafari
            ? "tell application id \"\(browser.bundleID)\" to get URL of front document"
            : "tell application id \"\(browser.bundleID)\" to get URL of active tab of front window"
        let url = await Task.detached { () -> String? in
            var error: NSDictionary?
            let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
            return result?.stringValue
        }.value
        guard let url, url.hasPrefix("http") else { return nil }
        return url
    }
}
