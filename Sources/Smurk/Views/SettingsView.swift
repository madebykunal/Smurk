import AppKit
import ServiceManagement
import SwiftUI

// MARK: - Window

/// The small Settings window: close button only, can't be resized, minimised or made full screen.
/// It's created when opened and released when closed, so it costs nothing the rest of the time.
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private let model: AppModel
    private var window: NSWindow?
    /// The last height the page asked for (it can arrive before the window is ready).
    private var wantedHeight: CGFloat = 0

    static let width: CGFloat = 460

    init(model: AppModel) {
        self.model = model
    }

    func show(tab: SettingsTab = .general) {
        if let window {
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
            return
        }
        let window = SettingsWindow(
            contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 300),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: true
        )
        window.title = "Smurk Settings"
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.fullScreenNone, .moveToActiveSpace]
        window.standardWindowButton(.miniaturizeButton)?.isHidden = true
        window.standardWindowButton(.zoomButton)?.isHidden = true
        window.delegate = self

        let host = NSHostingController(rootView: SettingsView(tab: tab) { [weak self] height in
            self?.fit(contentHeight: height)
        }.environment(model))
        host.sizingOptions = []   // the window's height is set by fit(), with animation
        self.window = window
        window.contentViewController = host
        host.view.layoutSubtreeIfNeeded()
        // Setting the content can shrink the window to the view's minimum; size it to the page.
        fit(contentHeight: wantedHeight)
        window.center()

        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    /// Resizes the window to the current tab, keeping its top edge in place.
    private func fit(contentHeight: CGFloat) {
        if contentHeight > 0 { wantedHeight = contentHeight }
        guard let window, wantedHeight > 0 else { return }
        let size = NSSize(width: Self.width, height: wantedHeight.rounded(.up))
        var frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: size))
        guard abs(frame.height - window.frame.height) >= 1 else { return }
        frame.origin = NSPoint(x: window.frame.minX, y: window.frame.maxY - frame.height)
        guard window.isVisible else { return window.setFrame(frame, display: false) }
        // Same length and curve as the page crossfade, so both move as one.
        NSAnimationContext.runAnimationGroup { context in
            context.duration = SettingsView.switchDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            context.allowsImplicitAnimation = true
            window.animator().setFrame(frame, display: true)
        }
    }

    #if DEBUG
    /// The whole window as you see it, title bar included (for debug screenshots).
    func snapshot() -> NSBitmapImageRep? {
        guard let frameView = window?.contentView?.superview else { return nil }
        frameView.layoutSubtreeIfNeeded()
        guard let rep = frameView.bitmapImageRepForCachingDisplay(in: frameView.bounds) else { return nil }
        frameView.cacheDisplay(in: frameView.bounds, to: rep)
        return rep
    }

    func close() { window?.close() }
    #endif

    func windowWillClose(_ notification: Notification) {
        // Let the close finish, then free the views.
        let closing = window
        window = nil
        DispatchQueue.main.async { closing?.contentViewController = nil }
    }
}

/// Closes with Esc or ⌘W (Smurk has no menu bar of its own to provide them).
private final class SettingsWindow: NSWindow {
    override func cancelOperation(_ sender: Any?) { performClose(sender) }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags == .command, event.charactersIgnoringModifiers == "w" {
            performClose(nil)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

// MARK: - Tabs

enum SettingsTab: String, CaseIterable, Identifiable {
    case general, downloads, about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .downloads: "Downloads"
        case .about: "About"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .downloads: "arrow.down.circle"
        case .about: "info.circle"
        }
    }
}

struct SettingsView: View {
    static let switchDuration: TimeInterval = 0.24

    @State private var tab: SettingsTab
    /// Reports the height the window should have for the selected tab.
    private let onHeightChange: (CGFloat) -> Void

    @State private var barHeight: CGFloat = 0
    @State private var heights: [SettingsTab: CGFloat] = [:]
    @Namespace private var namespace

    init(tab: SettingsTab = .general, onHeightChange: @escaping (CGFloat) -> Void = { _ in }) {
        _tab = State(initialValue: tab)
        self.onHeightChange = onHeightChange
    }

    var body: some View {
        VStack(spacing: 0) {
            tabBar
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { barHeight = $0 }
            Divider()
            // All pages stay loaded (they're small): switching is only a crossfade, and every
            // page's height is known ahead, so the window starts resizing at the same moment.
            ZStack(alignment: .top) {
                ForEach(SettingsTab.allCases) { page in
                    let shown = page == tab
                    content(page)
                        .opacity(shown ? 1 : 0)
                        .allowsHitTesting(shown)
                        .accessibilityHidden(!shown)
                }
            }
            // minHeight 0: take the window's height (not the tallest page's) and pin pages to the top.
            .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top)
            .clipped()
        }
        .frame(width: SettingsWindowController.width)
        .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
        .onChange(of: height(for: tab), initial: true) { _, height in
            if height > 0 { onHeightChange(height) }
        }
    }

    private func height(for tab: SettingsTab) -> CGFloat {
        guard let page = heights[tab], barHeight > 0 else { return 0 }
        return barHeight + 1 + page
    }

    private var tabBar: some View {
        HStack(spacing: 6) {
            ForEach(SettingsTab.allCases) { item in
                let selected = item == tab
                Button {
                    guard item != tab else { return }
                    withAnimation(.easeInOut(duration: Self.switchDuration)) { tab = item }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: item.symbol)
                            .font(.system(size: 21, weight: .regular))
                            .frame(height: 26)
                        Text(item.title)
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(selected ? Color.accentColor : .secondary)
                    .frame(width: 78, height: 54)
                    .background {
                        if selected {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(.quaternary.opacity(0.8))
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(.white.opacity(0.08)))
                                .matchedGeometryEffect(id: "tab", in: namespace)
                        }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.top, 2)
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity)
    }

    private func content(_ page: SettingsTab) -> some View {
        Group {
            switch page {
            case .general: GeneralSettings()
            case .downloads: DownloadSettings()
            case .about: AboutSettings()
            }
        }
        .padding(20)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { heights[page] = $0 }
    }
}

// MARK: - General

struct GeneralSettings: View {
    @State private var openAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        VStack(spacing: 14) {
            SettingsGroup {
                SettingsRow("Open at Login", symbol: "power", color: .green) {
                    SettingsToggle("Open at Login", isOn: $openAtLogin)
                }
            }
            .onChange(of: openAtLogin) { _, on in
                do {
                    if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                } catch {
                    openAtLogin = SMAppService.mainApp.status == .enabled
                }
            }

            SettingsGroup {
                UpdatesRow()
            }
        }
    }
}

/// One row for keeping the download engine current; which tools are inside doesn't matter here.
struct UpdatesRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let tools = model.tools
        SettingsRow("Updates", subtitle: subtitle, symbol: "arrow.triangle.2.circlepath", color: .blue) {
            if tools.isBusy {
                ProgressView().controlSize(.small)
            } else if tools.hasUpdates {
                SettingsButton("Update", prominent: true) { Task { await tools.installAvailableUpdates() } }
                    .disabled(model.hasActiveDownloads)
            } else {
                SettingsButton(tools.hasFailures ? "Try Again" : "Check for Updates") {
                    Task { await tools.updateAll() }
                }
                .disabled(model.hasActiveDownloads)
            }
        }
        .animation(.easeInOut(duration: 0.15), value: tools.isBusy)
    }

    private var subtitle: String {
        let tools = model.tools
        if tools.isUpdating { return "Updating…" }
        if tools.isBusy { return "Checking…" }
        if tools.hasUpdates {
            return model.hasActiveDownloads ? "Update ready. Installs when downloads finish." : "An update is ready."
        }
        if tools.hasFailures { return "Couldn’t check. Are you online?" }
        return "Up to date · \(formatLastChecked(tools.lastCheck))"
    }
}

// MARK: - Downloads

struct DownloadSettings: View {
    @Environment(AppModel.self) private var model
    @AppStorage(Settings.loginsFrom) private var loginsFrom = LoginSource.none
    @State private var showingSignInHelp = false

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 14) {
            SettingsGroup {
                SettingsRow("Save Files to", symbol: "folder.fill", color: .blue) {
                    FolderPicker(folder: $model.saveFolder)
                }
            }

            SettingsGroup {
                SettingsRow("Video Quality", symbol: "film", color: .orange) {
                    SettingsPicker(options: Quality.allCases, selection: $model.quality) { $0.label }
                }
                SettingsRow("Audio", symbol: "music.note", color: .pink) {
                    SettingsPicker(options: AudioFormat.preferences(moreFormats: model.moreAudioFormats),
                                   selection: $model.audioFormat) {
                        $0 == .original ? "Original Track" : $0.codecName
                    }
                }
                SettingsRow("More Audio Formats", subtitle: "Adds AAC, Opus, FLAC, ALAC and WAV.",
                            symbol: "waveform", color: .indigo) {
                    SettingsToggle("More Audio Formats", isOn: $model.moreAudioFormats)
                }
            }

            SettingsGroup {
                SettingsRow("Use Sign-ins from", symbol: "person.crop.circle.badge.checkmark", color: .purple) {
                    SettingsPicker(options: LoginSource.allCases, selection: $loginsFrom) { $0.label }
                } accessory: {
                    Button {
                        showingSignInHelp.toggle()
                    } label: {
                        Image(systemName: "questionmark.circle")
                            .font(.system(size: 16))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("About sign-ins")
                    .popover(isPresented: $showingSignInHelp, arrowEdge: .bottom) {
                        Text("For videos you can only watch when signed in, Smurk can use the sign-in from your browser. It stays on this Mac and is only sent to the site the video is on.")
                            .font(.callout)
                            .frame(width: 260)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(14)
                    }
                }
            }
        }
    }
}

/// Folder pop-up in the same style as the other pop-ups: common folders, the chosen one, "Other…".
struct FolderPicker: View {
    @Binding var folder: URL

    private static let common: [URL] = [.downloadsDirectory, .desktopDirectory, .moviesDirectory, .musicDirectory]

    var body: some View {
        SettingsPopup(icon: Self.icon(for: folder), text: FileManager.default.displayName(atPath: folder.path)) {
            Picker(selection: selection) {
                ForEach(choices, id: \.path) { url in
                    Label {
                        Text(FileManager.default.displayName(atPath: url.path))
                    } icon: {
                        Image(nsImage: Self.icon(for: url))
                    }
                    .tag(url.path)
                }
            } label: { EmptyView() }
            .pickerStyle(.inline)
            .labelsHidden()
            Divider()
            Button("Other…") { chooseFolder() }
        }
        .help(folder.path)
    }

    private var choices: [URL] {
        Self.common.contains { $0.path == folder.path } ? Self.common : Self.common + [folder]
    }

    private var selection: Binding<String> {
        Binding(get: { folder.path }, set: { folder = URL(filePath: $0, directoryHint: .isDirectory) })
    }

    private static func icon(for url: URL) -> NSImage {
        let image = NSWorkspace.shared.icon(forFile: url.path)
        image.size = NSSize(width: 16, height: 16)
        return image
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = folder
        panel.prompt = "Save Here"
        panel.message = "Choose where Smurk saves your downloads"
        let apply: (NSApplication.ModalResponse) -> Void = { response in
            if response == .OK, let url = panel.url { folder = url }
        }
        // Attached to the Settings window, so the new folder shows as soon as it's chosen.
        if let window = NSApp.keyWindow {
            panel.beginSheetModal(for: window, completionHandler: apply)
        } else {
            apply(panel.runModal())
        }
    }
}

// MARK: - About

struct AboutSettings: View {
    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    var body: some View {
        VStack(spacing: 14) {
            SettingsGroup {
                HStack(spacing: 12) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .frame(width: 44, height: 44)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Smurk").font(.body.weight(.semibold))
                        Text("Version \(version)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
            }

            SettingsGroup {
                SettingsRow("Website", symbol: "safari", color: .teal) {
                    SettingsButton("Open") {
                        NSWorkspace.shared.open(URL(string: "https://github.com/madebykunal/Smurk")!)
                    }
                }
                SettingsRow("Quit Smurk", symbol: "xmark", color: .gray) {
                    SettingsButton("Quit") { NSApp.terminate(nil) }
                }
            }
        }
    }
}

// MARK: - Building blocks

/// A rounded box of rows separated by thin lines, like System Settings.
struct SettingsGroup<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            Group(subviews: content) { rows in
                ForEach(rows) { row in
                    row
                    if row.id != rows.last?.id {
                        Divider().padding(.leading, 54).padding(.trailing, 14)
                    }
                }
            }
        }
        .background(.quinary.opacity(0.6), in: .rect(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.quaternary.opacity(0.6)))
    }
}

/// Colored icon, title (and optional explanation), and a control on the right.
struct SettingsRow<Trailing: View, Accessory: View>: View {
    let title: String
    var subtitle: String?
    let symbol: String
    let color: Color
    @ViewBuilder var trailing: Trailing
    @ViewBuilder var accessory: Accessory

    init(_ title: String, subtitle: String? = nil, symbol: String, color: Color,
         @ViewBuilder trailing: () -> Trailing,
         @ViewBuilder accessory: () -> Accessory) {
        self.title = title
        self.subtitle = subtitle
        self.symbol = symbol
        self.color = color
        self.trailing = trailing()
        self.accessory = accessory()
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(color.gradient, in: .rect(cornerRadius: 7, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .lineLimit(1)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            accessory
            trailing
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 52)
    }
}

extension SettingsRow where Accessory == EmptyView {
    init(_ title: String, subtitle: String? = nil, symbol: String, color: Color,
         @ViewBuilder trailing: () -> Trailing) {
        self.init(title, subtitle: subtitle, symbol: symbol, color: color, trailing: trailing) { EmptyView() }
    }
}

/// Pop-up menus all share one look and width, so their edges line up from row to row.
struct SettingsPicker<Value: Hashable & Identifiable>: View {
    let options: [Value]
    @Binding var selection: Value
    let title: (Value) -> String

    var body: some View {
        SettingsPopup(text: title(selection)) {
            Picker(selection: $selection) {
                ForEach(options) { Text(title($0)).tag($0) }
            } label: { EmptyView() }
            .pickerStyle(.inline)
            .labelsHidden()
        }
    }
}

struct SettingsPopup<Items: View>: View {
    static var width: CGFloat { 172 }

    var icon: NSImage?
    let text: String
    @ViewBuilder var items: Items
    @State private var hovering = false

    var body: some View {
        Menu {
            items
        } label: {
            HStack(spacing: 6) {
                if let icon { Image(nsImage: icon) }
                Text(text)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 4)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .frame(width: Self.width, height: 28)
            .contentShape(.rect)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .frame(width: Self.width, height: 28)
        .background(.quaternary.opacity(hovering ? 1 : 0.7), in: .rect(cornerRadius: 7, style: .continuous))
        .contentShape(.rect(cornerRadius: 7))
        .onHover { hovering = $0 }
    }
}

struct SettingsToggle: View {
    let title: String
    @Binding var isOn: Bool

    init(_ title: String, isOn: Binding<Bool>) {
        self.title = title
        _isOn = isOn
    }

    var body: some View {
        Toggle(title, isOn: $isOn)
            .labelsHidden()
            .toggleStyle(.switch)
    }
}

/// Buttons in rows: one size and style; "prominent" for the one thing worth doing now.
struct SettingsButton: View {
    let title: String
    var prominent = false
    let action: () -> Void

    init(_ title: String, prominent: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.prominent = prominent
        self.action = action
    }

    var body: some View {
        if prominent {
            Button(title, action: action).buttonStyle(.borderedProminent)
        } else {
            Button(title, action: action).buttonStyle(.bordered)
        }
    }
}
