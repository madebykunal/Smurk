import AppKit
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(Settings.loginsFrom) private var loginsFrom = LoginSource.none
    @AppStorage(Settings.autoUpdate) private var autoUpdate = true
    @AppStorage(Settings.saveFolder) private var saveFolder = ""
    @State private var openAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ZStack {
                Text("Settings").font(.headline)
                HStack {
                    Button {
                        model.showingSettings = false
                    } label: {
                        Label("Back", systemImage: "chevron.left")
                            .font(.callout.weight(.medium))
                    }
                    .buttonStyle(.borderless)
                    Spacer()
                }
            }

            section("Saving") {
                row("Save downloads to") {
                    Button(action: chooseFolder) {
                        HStack(spacing: 4) {
                            Image(systemName: "folder")
                            Text(Settings.saveFolderURL.lastPathComponent)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        .frame(maxWidth: 150, alignment: .trailing)
                    }
                    .buttonStyle(.borderless)
                    .help(Settings.saveFolderURL.path)
                }
            }

            section("Signed-in videos") {
                row("Use sign-ins from") {
                    MenuPicker(options: LoginSource.allCases, selection: $loginsFrom) { $0.label }
                }
                Text("For videos you can only watch when signed in. Smurk reads the sign-in from that browser on this Mac only.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            section("General") {
                row("Open Smurk when you log in") {
                    Toggle("Open Smurk when you log in", isOn: $openAtLogin)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }
                .onChange(of: openAtLogin) { _, on in
                    do {
                        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                    } catch {
                        openAtLogin = SMAppService.mainApp.status == .enabled
                    }
                }
            }

            ToolsSection(autoUpdate: $autoUpdate)

            Divider()

            HStack {
                Text("Smurk \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                Spacer()
                Button("Quit Smurk") { NSApp.terminate(nil) }
                    .buttonStyle(.borderless)
                    .font(.callout)
            }
        }
        .padding(16)
        .frame(width: panelWidth)
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = Settings.saveFolderURL
        panel.prompt = "Save Here"
        panel.message = "Choose where Smurk saves your downloads"
        NSApp.activate()
        if panel.runModal() == .OK, let url = panel.url {
            saveFolder = url.path
        }
    }
}

func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
    VStack(alignment: .leading, spacing: 8) {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
        VStack(alignment: .leading, spacing: 10) {
            content()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quinary, in: .rect(cornerRadius: 12, style: .continuous))
    }
}

func row<Trailing: View>(_ label: String, @ViewBuilder trailing: () -> Trailing) -> some View {
    HStack(spacing: 8) {
        Text(label)
            .lineLimit(1)
        Spacer(minLength: 8)
        trailing()
    }
}

struct ToolsSection: View {
    @Environment(AppModel.self) private var model
    @Binding var autoUpdate: Bool

    var body: some View {
        section("Built-in tools") {
            ForEach(Tool.allCases) { tool in
                ToolRow(tool: tool)
                Divider()
            }
            row("Update automatically") {
                Toggle("Update automatically", isOn: $autoUpdate)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
            }
            HStack(spacing: 6) {
                Text(footnote)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if model.tools.isBusy {
                    ProgressView().controlSize(.small)
                } else if model.tools.hasUpdates {
                    Button("Update all") { Task { await model.tools.installAvailableUpdates() } }
                        .buttonStyle(.borderless)
                        .font(.caption.weight(.semibold))
                        .disabled(model.hasActiveDownloads)
                } else {
                    Button("Check now") { Task { await model.tools.checkForUpdates() } }
                        .buttonStyle(.borderless)
                        .font(.caption)
                }
            }
        }
    }

    private var footnote: String {
        if model.hasActiveDownloads { return "Updates wait until your downloads finish." }
        let when = formatLastChecked(model.tools.lastCheck)
        return autoUpdate ? "Checks and updates once a day. \(when)." : "Checks once a day. \(when)."
    }
}

struct ToolRow: View {
    @Environment(AppModel.self) private var model
    let tool: Tool

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(tool.name).font(.callout.weight(.medium))
                    Text(model.tools.versions[tool] ?? "")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Text(tool.purpose)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            trailing
        }
    }

    @ViewBuilder
    private var trailing: some View {
        switch model.tools.status[tool] ?? .unknown {
        case .checking:
            ProgressView().controlSize(.small)
        case .updating:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Updating…").font(.caption).foregroundStyle(.secondary)
            }
        case .upToDate:
            Label("Up to date", systemImage: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(.green)
        case .available(let version):
            Button("Update to \(version)") { Task { await model.tools.update(tool) } }
                .buttonStyle(.glassProminent)
                .controlSize(.small)
                .disabled(model.hasActiveDownloads)
        case .failed:
            Button("Try again") { Task { await model.tools.checkAndUpdate(tool) } }
                .buttonStyle(.glass)
                .controlSize(.small)
                .disabled(model.hasActiveDownloads)
                .help("Couldn’t reach the update server.")
        case .unknown:
            Button("Update") { Task { await model.tools.checkAndUpdate(tool) } }
                .buttonStyle(.glass)
                .controlSize(.small)
                .disabled(model.hasActiveDownloads || !model.tools.isReady)
        }
    }
}
