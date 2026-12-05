import AppKit
import UserNotifications

/// Shows a notification when a download finishes. Clicking it shows the file in Finder.
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Notifier()
    private var asked = false

    func setUp() {
        UNUserNotificationCenter.current().delegate = self
    }

    func requestPermission() {
        guard !asked else { return }
        asked = true
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func downloaded(_ job: DownloadJob) {
        let content = UNMutableNotificationContent()
        content.title = job.files.count > 1 ? "\(job.files.count) files downloaded" : "Downloaded"
        content.body = job.title
        content.sound = .default
        content.userInfo = ["files": job.files.map(\.path), "folder": job.folder.path]
        let request = UNNotificationRequest(identifier: job.id.uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        let files = (info["files"] as? [String] ?? []).map { URL(filePath: $0) }
        let folder = (info["folder"] as? String).map { URL(filePath: $0) }
        await MainActor.run {
            if !files.isEmpty {
                NSWorkspace.shared.activateFileViewerSelecting(files)
            } else if let folder {
                NSWorkspace.shared.open(folder)
            }
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
