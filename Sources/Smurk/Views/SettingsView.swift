import AppKit
import ServiceManagement
import SwiftUI

// MARK: - Window

/// The small Settings window: close button only, can't be resized, minimised or made full screen.
/// It's created when opened and released when closed, so it costs nothing the rest of the time.
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private let model: AppModel
    private var window: NSWindow?

    static let width: CGFloat = 460

    init(model: AppModel) {
        self.model = model
    }

    func show() {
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

        let host = NSHostingController(rootView: SettingsView { [weak self] height in
            self?.fit(contentHeight: height)
        }.environment(model))
        host.sizingOptions = []   // the window's height is set by fit(), with animation
        window.contentViewController = host
        host.view.layoutSubtreeIfNeeded()
        window.center()
        self.window = window

        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    /// Resizes the window to the current tab, keeping its top edge in place.
    private func fit(contentHeight: CGFloat) {
        guard let window else { return }
        let size = NSSize(width: Self.width, height: contentHeight.rounded(.up))
        var frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: size))
        guard abs(frame.height - window.frame.height) >= 1 else { return }
        frame.origin = NSPoint(x: window.frame.minX, y: window.frame.maxY - frame.height)
        window.setFrame(frame, display: true, animate: window.isVisible)
    }

    func windowWillClose(_ notification: Notification) {
        // Let the close finish, then free the views.
        let closing = window
        window = nil
        DispatchQueue.main.async { closing?.contentViewController = nil }
    }
}

/// Closes with Esc or ⌘W (Smurk has no menu bar of its own to provide them), and resizes briskly.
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

    override func animationResizeTime(_ newFrame: NSRect) -> TimeInterval { 0.22 }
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
    @State private var tab: SettingsTab
    /// Reports the height the window should have for the selected tab.
    var onHeightChange: (CGFloat) -> Void = { _ in }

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
            ZStack(alignment: .top) {
                page(tab)
                    .id(tab)
                    .transition(.opacity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .clipped()
        }
        .frame(width: SettingsWindowController.width)
        .frame(maxHeight: .infinity, alignment: .top)
        .onChange(of: targetHeight, initial: true) { _, height in
            if height > 0 { onHeightChange(height) }
        }
    }

    private var targetHeight: CGFloat {
        guard let page = heights[tab] else { return 0 }
        return barHeight + 1 + page
    }

    private var tabBar: some View {
        HStack(spacing: 6) {
            ForEach(SettingsTab.allCases) { item in
                let selected = item == tab
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { tab = item }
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

    @ViewBuilder
    private func page(_ tab: SettingsTab) -> some View {
        Group {
            switch tab {
            case .general: GeneralSettings()
            case .downloads: DownloadSettings()
            case .about: AboutSettings()
            }
        }
        .padding(20)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { heights[tab] = $0 }
    }
}

// MARK: - General

struct GeneralSettings: View {
    @State private var openAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        VStack(spacing: 14) {
            SettingsGroup {
                SettingsRow("Open at Login", symbol: "power", color: .green) {
                    Toggle("Open at Login", isOn: $openAtLogin)
                        .labelsHidden()
                        .toggleStyle(.switch)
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
                Button("Update") { Task { await tools.installAvailableUpdates() } }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.hasActiveDownloads)
            } else {
                Button(tools.hasFailures ? "Try Again" : "Check for Updates") {
                    Task { await tools.updateAll() }
                }
                .buttonStyle(.bordered)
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
        return "Up to date. \(formatLastChecked(tools.lastCheck)). Updates itself daily."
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
                    FolderMenu(folder: $model.saveFolder)
                }
            }

            SettingsGroup {
                SettingsRow("Video Quality", symbol: "film", color: .orange) {
                    SettingsPicker(options: Quality.allCases, selection: $model.quality) { $0.label }
                }
                SettingsRow("Audio Format", symbol: "music.note", color: .pink) {
                    SettingsPicker(options: AudioFormat.allCases, selection: $model.audioFormat) { $0.label }
                }
            }

            SettingsGroup {
                SettingsRow("Use Sign-ins from", symbol: "person.crop.circle.badge.checkmark", color: .purple) {
                    HStack(spacing: 8) {
                        Button {
                            showingSignInHelp.toggle()
                        } label: {
                            Image(systemName: "questionmark.circle")
                                .font(.system(size: 17))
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
                        SettingsPicker(options: LoginSource.allCases, selection: $loginsFrom) { $0.label }
                    }
                }
            }
        }
    }
}

/// A pop-up like Finder's: common folders, the current one, and "Other…".
struct FolderMenu: View {
    @Binding var folder: URL

    private static let common: [URL] = [.downloadsDirectory, .desktopDirectory, .moviesDirectory, .musicDirectory]

    var body: some View {
        Menu {
            Picker(selection: path) {
                ForEach(choices, id: \.path) { url in
                    Label {
                        Text(Self.name(of: url))
                    } icon: {
                        Image(nsImage: Self.icon(for: url))
                    }
                    .tag(url.path)
                }
            } label: { EmptyView() }
            .pickerStyle(.inline)
            .labelsHidden()
            Divider()
            Button("Other…", action: chooseFolder)
        } label: {
            HStack(spacing: 6) {
                Image(nsImage: Self.icon(for: folder))
                Text(Self.name(of: folder))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .fixedSize()
        .frame(maxWidth: 200, alignment: .trailing)
        .help(folder.path)
    }

    /// The common folders, plus the chosen one when it's somewhere else.
    private var choices: [URL] {
        Self.common.contains { $0.path == folder.path } ? Self.common : Self.common + [folder]
    }

    private var path: Binding<String> {
        Binding(get: { folder.path }, set: { folder = URL(filePath: $0, directoryHint: .isDirectory) })
    }

    private static func name(of url: URL) -> String {
        FileManager.default.displayName(atPath: url.path)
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
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Smurk").font(.title3.weight(.semibold))
                    Text("Version \(version)")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.horizontal, 4)

            SettingsGroup {
                SettingsRow("Website", symbol: "safari", color: .teal) {
                    Link("GitHub", destination: URL(string: "https://github.com/madebykunal/Smurk")!)
                }
                SettingsRow("Quit Smurk", symbol: "xmark", color: .gray) {
                    Button("Quit") { NSApp.terminate(nil) }
                        .buttonStyle(.bordered)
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
struct SettingsRow<Trailing: View>: View {
    let title: String
    var subtitle: String?
    let symbol: String
    let color: Color
    @ViewBuilder var trailing: Trailing

    init(_ title: String, subtitle: String? = nil, symbol: String, color: Color, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.subtitle = subtitle
        self.symbol = symbol
        self.color = color
        self.trailing = trailing()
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
                    .font(.body)
                    .lineLimit(1)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .contentTransition(.opacity)
                }
            }
            Spacer(minLength: 12)
            trailing
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 50)
    }
}

/// A pop-up button that's only as wide as its choice.
struct SettingsPicker<Value: Hashable & Identifiable>: View {
    let options: [Value]
    @Binding var selection: Value
    let title: (Value) -> String

    var body: some View {
        Picker(selection: $selection) {
            ForEach(options) { Text(title($0)).tag($0) }
        } label: { EmptyView() }
        .labelsHidden()
        .pickerStyle(.menu)
        .fixedSize()
    }
}
