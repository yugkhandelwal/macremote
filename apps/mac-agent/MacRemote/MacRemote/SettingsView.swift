import AppKit
import SwiftUI

/// Settings, shown as a page inside the main window: general, connection, permissions, privacy and about.
struct SettingsView: View {
    @Bindable var model: AppModel
    var openSetup: () -> Void

    var body: some View {
        Page(title: "Settings") {
            SettingsGroup(title: "General") {
                SwitchRow(title: "Open MacRemote when you log in",
                          detail: model.runsFromApplications ? nil : "Move MacRemote to your Applications folder so it can open at login.",
                          symbol: "power",
                          isOn: Binding(get: { model.launchAtLogin }, set: { model.setLaunchAtLogin($0) }))
                SwitchRow(title: "Turn on remote access when MacRemote opens",
                          symbol: "antenna.radiowaves.left.and.right",
                          isOn: $model.settings.startRemoteAccessAtLaunch)
                SwitchRow(title: "Keep running in the menu bar",
                          symbol: "menubar.rectangle",
                          isOn: $model.settings.keepRunningInMenuBar)
                SwitchRow(title: "Keep this Mac awake",
                          detail: "Closing a laptop's lid still puts it to sleep.",
                          symbol: "sun.max",
                          isOn: $model.settings.keepAwake)
                    .onChange(of: model.settings.keepAwake) { model.remote?.updateSleepAssertion() }
            }

            SettingsGroup(title: "Connection",
                          footer: "Changing the address reconnects. Paired phones need the same one.") {
                SettingsRow(title: "Relay address", symbol: "network") {
                    TextField("Relay address", text: $model.settings.serverURL, prompt: Text("https://"))
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12).monospaced())
                        .frame(maxWidth: 320)
                        .onSubmit { Task { await model.checkRelay() } }
                }
                SettingsRow(title: "Check the address", detail: model.relayCheck?.text,
                            symbol: model.relayCheck.map { $0.ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill" } ?? "checkmark.seal",
                            symbolTint: model.relayCheck.map { $0.ok ? Palette.ready : Palette.warning } ?? Palette.action) {
                    HStack(spacing: 8) {
                        if model.checkingRelay { ProgressView().controlSize(.small) }
                        Button("Check and Use") { Task { await model.checkRelay() } }.disabled(model.checkingRelay)
                    }
                }
            }

            SettingsGroup(title: "Permissions") {
                PermissionRows(model: model)
            }

            SettingsGroup(title: "Privacy",
                          footer: "The log keeps 90 days of connections and file transfers, never your screen, typing, clipboard or files.") {
                SettingsRow(title: "End an idle session after", symbol: "timer") {
                    Picker("End a session after", selection: $model.settings.idleMinutes) {
                        ForEach(AppSettings.idleChoices, id: \.self) { minutes in
                            Text(minutes < 60 ? "\(minutes) minutes" : "\(minutes / 60) hour\(minutes == 60 ? "" : "s")").tag(minutes)
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                SettingsRow(title: "Activity log", symbol: "list.bullet.rectangle") {
                    Button("Open", action: model.openLog).disabled(!model.hasRelay)
                }
                SettingsRow(title: "End a session from any app", symbol: "keyboard") {
                    Text("⌃⌥⌘D").font(.system(size: 12, weight: .medium).monospaced()).foregroundStyle(Palette.inkSecondary)
                }
            }

            SettingsGroup(title: "About") {
                SettingsRow(title: "Setup assistant", symbol: "list.bullet.clipboard") {
                    Button("Open…", action: openSetup)
                }
                SettingsRow(title: "Version \(AppModel.version)", detail: updateText, symbol: "info.circle") {
                    switch model.update {
                    case .checking, .installing: ProgressView().controlSize(.small)
                    case .available: Button("Update") { Task { await model.installUpdate() } }
                    case .installed: Button("Reopen MacRemote", action: model.relaunch)
                    default: Button("Check for Updates") { Task { await model.checkForUpdate() } }
                    }
                }
                SwitchRow(title: "Check for updates every day",
                          detail: "Asks GitHub for the latest version number. Nothing installs until you click Update.",
                          symbol: "arrow.triangle.2.circlepath",
                          isOn: $model.settings.checkForUpdates)
            }
        }
    }

    private var updateText: String? {
        switch model.update {
        case .idle: nil
        case .checking: "Checking…"
        case .current: "This is the latest version."
        case let .available(release): "Version \(release.version) is available (\(ByteCountFormatter.string(fromByteCount: Int64(release.size), countStyle: .file)))."
        case let .installing(release): "Downloading and checking \(release.version)…"
        case let .installed(version): "Version \(version) is ready. Reopening disconnects your phone for a moment."
        case let .failed(reason): reason
        }
    }
}
