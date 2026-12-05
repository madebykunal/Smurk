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
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let model = AppModel()
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private lazy var settings = SettingsWindowController(model: model)

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = Brand.menuBarImage
            button.imagePosition = .imageLeading
            button.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
            button.target = self
            button.action = #selector(togglePopover)
        }

        // Closes when you click into another app.
        popover.behavior = .semitransient
        popover.animates = true
        popover.delegate = self

        model.openSettings = { [weak self] in
            self?.popover.performClose(nil)
            self?.settings.show()
        }

        trackProgress()
    }

    @objc private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            // The panel's views only exist while it's open, so a closed Smurk uses less memory.
            if popover.contentViewController == nil {
                let host = NSHostingController(rootView: MainView().environment(model))
                host.sizingOptions = .preferredContentSize   // popover follows the content's height
                popover.contentViewController = host
            }
            NSApp.activate()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        YTDLP.clearSavedLookups()
    }

    func popoverDidClose(_ notification: Notification) {
        popover.contentViewController = nil
    }

    /// Shows the overall download percentage next to the icon while downloads run.
    private func trackProgress() {
        let progress = withObservationTracking {
            model.overallProgress
        } onChange: { [weak self] in
            Task { @MainActor in self?.trackProgress() }
        }
        let title = progress.map { " \(Int($0 * 100))%" } ?? ""
        if statusItem.button?.title != title { statusItem.button?.title = title }
    }
}
