import AppKit
import SwiftUI

/// The main window: what's happening now at the top, then phones, shared folders and permissions.
struct HomeView: View {
    @Bindable var model: AppModel
    var openSettings: () -> Void
    var openSetup: () -> Void
    var chooseFolder: () -> Void
    var confirmWholeMac: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            header
            Form {
                Section { StatusPanel(model: model, openSettings: openSettings, openSetup: openSetup) }
                phonesSection
                foldersSection
                if needsPermission { permissionsSection }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
        }
        .frame(minWidth: 620, idealWidth: 680, minHeight: 600, idealHeight: 720)
        .background(.background)
        // Check permissions when MacRemote comes to the front, and keep checking only while one is missing.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in model.refreshPermissions() }
        .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in
            if !model.screenAccess || model.accessibility == .missing { model.refreshPermissions() }
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            Image(nsImage: AppModel.appIcon)
                .resizable()
                .frame(width: 44, height: 44)
                .accessibilityHidden(true)
            Text("MacRemote").font(.title2.weight(.semibold))
            Spacer(minLength: 12)
            Button(action: openSettings) { Image(systemName: "gearshape") }
                .buttonStyle(.borderless)
                .help("Settings")
                .accessibilityLabel("Settings")
            Toggle("Remote access", isOn: Binding(get: { model.isOn }, set: { model.setRemoteAccess($0) }))
                .toggleStyle(.switch)
                .controlSize(.large)
                .labelsHidden()
                .disabled(!model.hasRelay)
                .help(model.isOn ? "Turn remote access off" : "Turn remote access on")
                .accessibilityLabel("Remote access")
        }
        .font(.title3)
        .padding(.horizontal, 28)
        .padding(.top, 20)
        .padding(.bottom, 2)
    }

    // MARK: Phones

    private var phonesSection: some View {
        Section {
            if model.phones.isEmpty {
                Text("No phones paired yet.").foregroundStyle(.secondary)
            }
            ForEach(model.phones, id: \.id) { phone in
                PhoneRow(phone: phone, connected: model.session?.phoneName == phone.name) { model.removePhone(phone) }
            }
        } header: {
            HStack {
                Text("Paired phones")
                Spacer()
                if model.pairingLink == nil {
                    Button("Pair a Phone…", action: model.pairPhone)
                        .buttonStyle(.link)
                        .disabled(!model.hasRelay)
                }
            }
        }
    }

    // MARK: Folders

    private var foldersSection: some View {
        Section {
            if model.sharesWholeMac {
                Label {
                    Text("The whole Mac is shared. Phones that can control this Mac can open and add files anywhere you can.")
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
                .font(.callout.weight(.medium))
            }
            if model.folders.isEmpty {
                Text("No folders shared. Phones can't see any files.").foregroundStyle(.secondary)
            }
            ForEach(model.folders, id: \.id) { folder in
                HStack(spacing: 10) {
                    Image(systemName: folder.isWholeMac ? "internaldrive" : "folder")
                        .foregroundStyle(folder.isWholeMac ? Color.orange : Color.accentColor)
                        .frame(width: 22)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(folder.isWholeMac ? "Whole Mac" : folder.name)
                        Text(folder.isWholeMac ? "Every file you can open" : (folder.path as NSString).abbreviatingWithTildeInPath)
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    }
                    Spacer()
                    Button("Stop Sharing") { model.stopSharing(folder) }
                }
            }
        } header: {
            HStack {
                Text("Shared folders")
                Spacer()
                Menu("Share…") {
                    Button("Share a Folder…", action: chooseFolder)
                    if !model.sharesWholeMac {
                        Divider()
                        Button("Share Whole Mac…", action: confirmWholeMac)
                    }
                }
                .menuStyle(.button)
                .buttonStyle(.link)
                .fixedSize()
                .disabled(!model.hasRelay)
            }
        } footer: {
            Text("Only phones allowed to control this Mac can use shared files.")
                .foregroundStyle(.secondary)
        }
    }

    // MARK: Permissions

    private var needsPermission: Bool {
        !model.screenAccess || model.accessibility == .missing || model.accessibility == .ignored
    }

    private var permissionsSection: some View {
        Section {
            PermissionRow(title: "Screen Recording", detail: "Lets your phone see this Mac's screen.",
                          state: screenState, actionTitle: model.screenAccess ? nil : "Allow…") { model.requestScreenAccess() }
            PermissionRow(title: "Accessibility", detail: accessibilityDetail, state: accessibilityState,
                          actionTitle: accessibilityActionTitle) { accessibilityAction() }
        } header: {
            Text("Permissions")
        }
    }

    private var accessibilityDetail: String {
        switch model.accessibility {
        case .ignored: CapabilityProbe.staleAccessMessage
        default: "Lets a phone with control click and type. Without it, phones can only view."
        }
    }

    private var accessibilityState: PermissionRow.State {
        switch model.accessibility {
        case .missing: .needed("Needed for control")
        case .allowed: .ok("Allowed")
        case .works: .ok("Working")
        case .ignored: .needed("Not working")
        }
    }

    private var screenState: PermissionRow.State { model.screenAccess ? .ok("Allowed") : .needed("Needed") }

    private var accessibilityActionTitle: String? {
        switch model.accessibility {
        case .missing, .ignored: "Open Settings…"
        case .allowed: "Test"
        case .works: nil
        }
    }

    private func accessibilityAction() {
        if model.accessibility == .allowed { model.testControl() } else { model.requestAccessibility() }
    }
}

/// The large panel at the top: off, connecting, ready, pairing, or a phone connected.
private struct StatusPanel: View {
    @Bindable var model: AppModel
    var openSettings: () -> Void
    var openSetup: () -> Void

    var body: some View {
        Group {
            if let error = model.startupError {
                panel(symbol: "exclamationmark.octagon", tint: .red, title: "MacRemote can't start", detail: error) { EmptyView() }
            } else if !model.hasRelay {
                panel(symbol: "network", tint: .accentColor, title: "Finish setting up",
                      detail: "Add your relay address so your iPhone can reach this Mac from anywhere.") {
                    Button("Set Up MacRemote…", action: openSetup).buttonStyle(.borderedProminent)
                }
            } else if let link = model.pairingLink {
                PairingPanel(link: link, expires: model.pairingExpires, cancel: model.cancelPairing)
            } else if let session = model.session {
                SessionPanel(session: session, disconnect: model.disconnect)
            } else {
                switch model.state {
                case .off:
                    panel(symbol: "power", tint: .secondary, title: "Remote access is off",
                          detail: "Turn it on so your paired iPhone can connect.") {
                        Button("Turn On") { model.setRemoteAccess(true) }.buttonStyle(.borderedProminent)
                    }
                case .connecting:
                    panel(symbol: nil, tint: .secondary, title: "Connecting to your relay…",
                          detail: "MacRemote keeps trying until it's reachable.") { EmptyView() }
                case .ready, .inSession:
                    panel(symbol: "checkmark.circle.fill", tint: .green, title: "Ready for your iPhone",
                          detail: model.phones.isEmpty ? "Pair your iPhone to connect from anywhere."
                              : "Open MacRemote on your iPhone to connect.") {
                        if model.phones.isEmpty {
                            Button("Pair a Phone…", action: model.pairPhone).buttonStyle(.borderedProminent)
                        }
                    }
                }
            }
        }
        .padding(.vertical, 8)
    }

    private func panel<Actions: View>(symbol: String?, tint: Color, title: String, detail: String,
                                      @ViewBuilder actions: () -> Actions) -> some View {
        HStack(alignment: .center, spacing: 16) {
            ZStack {
                Circle().fill(tint.opacity(0.14)).frame(width: 48, height: 48)
                if let symbol {
                    Image(systemName: symbol).font(.system(size: 22, weight: .medium)).foregroundStyle(tint)
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            actions()
        }
    }
}

private struct SessionPanel: View {
    let session: RemoteController.SessionSummary
    let disconnect: () -> Void

    var body: some View {
        HStack(spacing: 16) {
            ZStack {
                Circle().fill(Color.accentColor.opacity(0.16)).frame(width: 48, height: 48)
                Image(systemName: "iphone.radiowaves.left.and.right").font(.system(size: 22, weight: .medium)).foregroundStyle(.tint)
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text("\(session.phoneName) is \(session.control ? "controlling" : "viewing") this Mac").font(.headline)
                TimelineView(.periodic(from: session.started, by: 1)) { context in
                    Text(detail(at: context.date)).font(.callout).foregroundStyle(.secondary)
                }
                if session.waitingForAccess {
                    Text("View only until Accessibility works for MacRemote.").font(.callout).foregroundStyle(.orange)
                }
            }
            Spacer(minLength: 8)
            Button("Disconnect", role: .destructive, action: disconnect)
        }
    }

    private func detail(at now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(session.started)))
        let clock = seconds >= 3600 ? String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
            : String(format: "%d:%02d", seconds / 60, seconds % 60)
        return (["Showing \(session.showing)", session.route, clock] as [String?]).compactMap { $0 }.joined(separator: " · ")
    }
}

private struct PairingPanel: View {
    let link: String
    let expires: Date?
    let cancel: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 20) {
            if let image = AppModel.qrCode(link) {
                Image(nsImage: image)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: 168, height: 168)
                    .padding(8)
                    .background(.white, in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityLabel("Pairing code")
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Pair your iPhone").font(.headline)
                VStack(alignment: .leading, spacing: 4) {
                    Text("1. On iPhone, open MacRemote from its Home Screen icon.")
                    Text("2. Tap **Scan Pairing Code** and point it at this code.")
                    Text("3. Approve the phone here when asked.")
                }
                .font(.callout)
                .foregroundStyle(.secondary)
                if let expires {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        let left = max(0, Int(expires.timeIntervalSince(context.date)))
                        Text("Works once, for \(left / 60):\(String(format: "%02d", left % 60)) more.")
                            .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                    }
                }
                Button("Cancel", action: cancel)
            }
            Spacer(minLength: 0)
        }
    }
}

private struct PhoneRow: View {
    let phone: PairedPhone
    let connected: Bool
    let remove: () -> Void
    @State private var confirming = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "iphone").foregroundStyle(.tint).frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(phone.name)
                    if connected {
                        Text("Connected").font(.caption.weight(.medium)).foregroundStyle(.green)
                    }
                }
                Text("\(phone.control ? "Can control and use files" : "View only") · paired \(phone.pairedAt.formatted(date: .abbreviated, time: .omitted))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Remove…") { confirming = true }
        }
        .confirmationDialog("Remove \(phone.name)?", isPresented: $confirming) {
            Button("Remove", role: .destructive, action: remove)
        } message: {
            Text("It's disconnected now and can't connect again until you pair it again.")
        }
    }
}

struct PermissionRow: View {
    enum State { case ok(String), needed(String) }
    let title: String
    let detail: String
    let state: State
    let actionTitle: String?
    let action: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            switch state {
            case .ok: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).frame(width: 22)
            case .needed: Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange).frame(width: 22)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            switch state {
            case let .ok(text), let .needed(text): Text(text).font(.callout).foregroundStyle(.secondary)
            }
            if let actionTitle { Button(actionTitle, action: action) }
        }
    }
}
