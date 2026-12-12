import AppKit
import SwiftUI

/// Settings: startup and menu bar, connection, privacy and security, and setup.
struct SettingsView: View {
    @Bindable var model: AppModel
    var openSetup: () -> Void

    var body: some View {
        Form {
            Section("General") {
                Toggle("Open MacRemote when you log in", isOn: Binding(get: { model.launchAtLogin }, set: { model.setLaunchAtLogin($0) }))
                if !model.runsFromApplications {
                    Text("Move MacRemote to your Applications folder so it can open at login.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Toggle("Turn on remote access when MacRemote opens", isOn: $model.settings.startRemoteAccessAtLaunch)
                Toggle("Keep running in the menu bar when the window is closed", isOn: $model.settings.keepRunningInMenuBar)
                Toggle("Keep this Mac awake while remote access is on", isOn: $model.settings.keepAwake)
                    .onChange(of: model.settings.keepAwake) { model.remote?.updateSleepAssertion() }
            }

            Section {
                LabeledContent("Relay address") {
                    TextField("Relay address", text: $model.settings.serverURL, prompt: Text("https://"))
                        .labelsHidden()
                        .multilineTextAlignment(.trailing)
                        .onSubmit { Task { await model.checkRelay() } }
                }
                HStack(spacing: 10) {
                    Button("Check and Use") { Task { await model.checkRelay() } }.disabled(model.checkingRelay)
                    if model.checkingRelay { ProgressView().controlSize(.small) }
                    if let check = model.relayCheck {
                        Label(check.text, systemImage: check.ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                            .foregroundStyle(check.ok ? Color.green : Color.orange)
                            .font(.callout)
                    }
                }
            } header: {
                Text("Connection")
            } footer: {
                Text("Your own Cloudflare relay. Changing it reconnects; paired phones need the same address.")
                    .foregroundStyle(.secondary)
            }

            Section("Permissions") {
                PermissionRow(title: "Screen Recording", detail: "Lets your phone see this Mac's screen.",
                              state: model.screenAccess ? .ok("Allowed") : .needed("Needed"),
                              actionTitle: model.screenAccess ? nil : "Allow…") { model.requestScreenAccess() }
                PermissionRow(title: "Accessibility", detail: "Lets a phone with control click and type.",
                              state: accessState, actionTitle: accessActionTitle) {
                    if model.accessibility == .missing { model.requestAccessibility() } else { model.testControl() }
                }
            }

            Section {
                Picker("End a session after", selection: $model.settings.idleMinutes) {
                    ForEach(AppSettings.idleChoices, id: \.self) { minutes in
                        Text(minutes < 60 ? "\(minutes) minutes idle" : "\(minutes / 60) hour\(minutes == 60 ? "" : "s") idle").tag(minutes)
                    }
                }
                LabeledContent("Activity log") {
                    Button("Open", action: model.openLog)
                }
            } header: {
                Text("Privacy")
            } footer: {
                Text("The activity log keeps 90 days of connections and file transfers. It never records your screen, typing, clipboard or file contents.")
                    .foregroundStyle(.secondary)
            }

            Section("About") {
                LabeledContent("Setup assistant") { Button("Open…", action: openSetup) }
                LabeledContent("Version") { Text(AppModel.version).foregroundStyle(.secondary).textSelection(.enabled) }
            }
        }
        .formStyle(.grouped)
        .frame(width: 540, height: 680)
    }

    private var accessState: PermissionRow.State {
        switch model.accessibility {
        case .missing: .needed("Needed")
        case .allowed: .ok("Allowed")
        case .works: .ok("Working")
        case .ignored: .needed("Not working")
        }
    }

    private var accessActionTitle: String {
        model.accessibility == .missing ? "Allow…" : "Test"
    }
}
