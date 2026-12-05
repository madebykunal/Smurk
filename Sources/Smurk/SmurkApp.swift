import AppKit
import Observation
import SwiftUI

@main
struct SmurkApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        // Everything lives in the menu bar popover; this scene is never shown.
        SwiftUI.Settings { EmptyView() }
    }
}

/// Menu bar item that opens a popover (with the little arrow pointing at the icon).
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = AppModel()
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = Brand.menuBarImage
            button.imagePosition = .imageLeading
            button.target = self
            button.action = #selector(togglePopover)
        }

        let host = NSHostingController(rootView: RootView().environment(model))
        host.sizingOptions = .preferredContentSize   // popover follows the content's height
        popover.contentViewController = host
        popover.behavior = .transient
        popover.animates = true

        trackProgress()
    }

    @objc private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            NSApp.activate()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    /// Shows the overall download percentage next to the icon while downloads run.
    private func trackProgress() {
        let progress = withObservationTracking {
            model.overallProgress
        } onChange: { [weak self] in
            Task { @MainActor in self?.trackProgress() }
        }
        statusItem.button?.title = progress.map { " \(Int($0 * 100))%" } ?? ""
        statusItem.button?.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
    }
}
