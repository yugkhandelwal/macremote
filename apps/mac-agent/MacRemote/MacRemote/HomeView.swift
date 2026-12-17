import AppKit
import SwiftUI
import SystemConfiguration

/// The pages of the main window. Settings is one of them, not a separate window.
enum MainPage: Hashable {
    case overview, phones, files, settings
}

/// Which page the main window shows; the app delegate changes it for ⌘, and the menu bar.
@MainActor
@Observable
final class MainNavigation {
    var page: MainPage? = .overview
}

/// The main window: a sidebar of pages, with this Mac's reachability and the remote access switch always in view.
/// The detail pane's atmosphere takes on the state's color, and short confirmations float up on glass.
struct HomeView: View {
    @Bindable var model: AppModel
    @Bindable var navigation: MainNavigation
    var openSetup: () -> Void
    var chooseFolder: () -> Void
    var confirmWholeMac: () -> Void
    @State private var hud: HUDMessage?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let reach = Reachability(model)
        NavigationSplitView {
            sidebar(reach)
                .navigationSplitViewColumnWidth(min: 210, ideal: 230, max: 270)
        } detail: {
            detail
                .id(navigation.page)
                .transition(.opacity)
                .overlay(alignment: .bottom) { hudLayer }
                .environment(\.ambientTint, reach.ambient)
                .navigationSplitViewColumnWidth(min: 580, ideal: 720)
        }
        .tint(Palette.actionFill)
        .frame(minWidth: 860, minHeight: 620)
        .animation(.easeInOut(duration: 0.15), value: navigation.page)
        .onChange(of: model.status) { _, text in show(text) }
        // Check permissions when MacRemote comes to the front, and keep checking only while one is missing.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in model.refreshPermissions() }
        .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in
            if !model.screenAccess || model.accessibility == .missing { model.refreshPermissions() }
        }
    }

    // MARK: HUD

    @ViewBuilder private var hudLayer: some View {
        if let hud {
            HUDView(message: hud)
                .padding(.bottom, 22)
                .padding(.horizontal, 24)
                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity).combined(with: .scale(scale: 0.96)))
                .id(hud.id)
        }
    }

    private func show(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let message = HUDMessage(text: text)
        withAnimation(Motion.pick(.bouncy(duration: 0.4, extraBounce: 0.05), reduce: reduceMotion)) { hud = message }
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
        Task {
            try? await Task.sleep(for: .seconds(2.6))
            if hud?.id == message.id { withAnimation(Motion.pick(Motion.standard, reduce: reduceMotion)) { hud = nil } }
        }
    }

    // MARK: Sidebar

    private func sidebar(_ reach: Reachability) -> some View {
        List(selection: $navigation.page) {
            Section("This Mac") {
                Label("Overview", systemImage: "laptopcomputer.and.iphone")
                    .badge(model.session != nil ? Text("Live").bold() : nil)
                    .tag(MainPage.overview)
                Label("Phones", systemImage: "iphone")
                    .badge(model.phones.count)
                    .tag(MainPage.phones)
                Label {
                    Text("Shared Files")
                } icon: {
                    Image(systemName: model.sharesWholeMac ? "exclamationmark.triangle.fill" : "folder")
                        .foregroundStyle(model.sharesWholeMac ? AnyShapeStyle(Palette.warning) : AnyShapeStyle(.tint))
                }
                .badge(model.folders.count)
                .tag(MainPage.files)
            }
            Section {
                Label {
                    Text("Settings")
                } icon: {
                    Image(systemName: model.needsPermission ? "exclamationmark.circle.fill" : "gearshape")
                        .foregroundStyle(model.needsPermission ? AnyShapeStyle(Palette.warning) : AnyShapeStyle(.tint))
                }
                .tag(MainPage.settings)
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom, spacing: 0) { reachabilityFooter(reach) }
    }

    /// Always visible: whether this Mac can be reached, and the switch that decides it.
    private func reachabilityFooter(_ reach: Reachability) -> some View {
        HStack(spacing: 10) {
            ZStack {
                Circle().fill(reach.tint.opacity(0.18)).frame(width: 30, height: 30)
                if let symbol = reach.symbol {
                    Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(reach.tint)
                        .contentTransition(.symbolEffect(.replace))
                } else {
                    ProgressView().controlSize(.mini)
                }
            }
            VStack(alignment: .leading, spacing: 1) {
                Text("Remote access").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.ink)
                    .lineLimit(1).fixedSize()
                Text(reach.word).font(.system(size: 11, weight: .medium)).foregroundStyle(reach.tint)
                    .contentTransition(.interpolate)
                    .lineLimit(1).fixedSize()
            }
            Spacer(minLength: 4)
            Toggle("Remote access", isOn: Binding(get: { model.isOn }, set: { model.setRemoteAccess($0) }))
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
                .disabled(!model.hasRelay)
                .help(model.isOn ? "Turn remote access off" : "Turn remote access on")
        }
        .padding(10)
        .background(Palette.surface.opacity(0.7), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.divider))
        .padding(.horizontal, 10)
        .padding(.bottom, 10)
        .animation(Motion.quick, value: reach)
        .accessibilityElement(children: .combine)
    }

    // MARK: Detail

    @ViewBuilder private var detail: some View {
        switch navigation.page ?? .overview {
        case .overview:
            OverviewPage(model: model, openSetup: openSetup, openSettings: { navigation.page = .settings })
        case .phones:
            PhonesPage(model: model)
        case .files:
            FilesPage(model: model, chooseFolder: chooseFolder, confirmWholeMac: confirmWholeMac)
        case .settings:
            SettingsView(model: model, openSetup: openSetup)
        }
    }
}

extension AppModel {
    var needsPermission: Bool { !screenAccess || accessibility == .missing || accessibility == .ignored }
}

// MARK: - Overview

private struct OverviewPage: View {
    @Bindable var model: AppModel
    var openSetup: () -> Void
    var openSettings: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The Mac's name. In test mode MACREMOTE_MAC_NAME replaces it, so screenshots don't carry a real name.
    private var computerName: String? {
        if AppSettings.testMode, let name = ProcessInfo.processInfo.environment["MACREMOTE_MAC_NAME"] { return name }
        return SCDynamicStoreCopyComputerName(nil, nil) as String?
    }

    var body: some View {
        Page(title: computerName ?? "This Mac") {
            SwiftUI.Group {
                if let link = model.pairingLink {
                    PairingCard(link: link, expires: model.pairingExpires, cancel: model.cancelPairing)
                        .transition(.blurReplace)
                } else {
                    StatusCard(model: model, openSetup: openSetup, openSettings: openSettings)
                        .transition(.blurReplace)
                }
            }
            .animation(Motion.pick(Motion.standard, reduce: reduceMotion), value: model.pairingLink)
            if model.needsPermission {
                SettingsGroup(title: "Needs attention") {
                    PermissionRows(model: model)
                }
            }
            if !model.recent.isEmpty {
                SettingsGroup(title: "Recent activity", action: ("Open Log", model.openLog)) {
                    ForEach(model.recent) { event in
                        ActivityRow(event: event)
                            .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                    }
                }
                .animation(Motion.pick(Motion.standard, reduce: reduceMotion), value: model.recent)
            }
        }
    }
}

/// One line of the activity log, with a symbol for its kind and how long ago it was.
private struct ActivityRow: View {
    let event: ActivityLog.Event

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            IconTile(symbol: kind.symbol, tint: kind.tint, size: 28)
            Text(event.text)
                .font(.system(size: 13))
                .foregroundStyle(Palette.ink)
                .lineLimit(2)
                .help(event.text)
            Spacer(minLength: 12)
            TimelineView(.everyMinute) { context in
                Text(when(from: context.date))
                    .font(.system(size: 12).monospacedDigit())
                    .foregroundStyle(Palette.inkSecondary)
            }
            .fixedSize()
            .help(event.date.formatted(date: .complete, time: .standard))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .accessibilityElement(children: .combine)
    }

    private func when(from now: Date) -> String {
        now.timeIntervalSince(event.date) < 60 ? "Just now" : event.date.formatted(.relative(presentation: .named, unitsStyle: .abbreviated))
    }

    private var kind: (symbol: String, tint: Color) {
        let text = event.raw.lowercased()
        if text.hasPrefix("refused") || text.hasPrefix("ignored") || text.contains("failed") || text.contains("couldn't") || text.contains("unavailable") {
            return ("exclamationmark.circle.fill", Palette.warning)
        }
        if text.hasPrefix("session started") { return ("iphone.radiowaves.left.and.right", Palette.action) }
        if text.hasPrefix("session ended") { return ("iphone.slash", Palette.inkSecondary) }
        if text.hasPrefix("sent ") { return ("arrow.up.doc", Palette.action) }
        if text.hasPrefix("received") || text.hasPrefix("saved") { return ("arrow.down.doc", Palette.action) }
        if text.contains("sharing") || text.hasPrefix("shared") { return ("folder", Palette.action) }
        if text.hasPrefix("paired") { return ("checkmark.circle.fill", Palette.ready) }
        return ("iphone", Palette.inkSecondary)
    }
}

/// The hero card at the top of Overview: 3D art, what's happening now, and the one action that fits.
/// During a session it becomes a live panel built around a large running timer.
private struct StatusCard: View {
    @Bindable var model: AppModel
    var openSetup: () -> Void
    var openSettings: () -> Void

    var body: some View {
        let reach = Reachability(model)
        HStack(alignment: .center, spacing: 28) {
            PairingHero(reachability: reach)
                .padding(.horizontal, 18)
                .padding(.vertical, 22)
                .frame(width: 300)
                .background(
                    LinearGradient(colors: [Palette.inset, Palette.inset.opacity(0.55)], startPoint: .top, endPoint: .bottom),
                    in: RoundedRectangle(cornerRadius: Metrics.insetRadius, style: .continuous)
                )
                .overlay(RoundedRectangle(cornerRadius: Metrics.insetRadius, style: .continuous).strokeBorder(Palette.divider.opacity(0.6)))
            VStack(alignment: .leading, spacing: 10) {
                if reach == .connected, let session = model.session {
                    LiveSession(session: session, disconnect: model.disconnect)
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        if let symbol = reach.symbol {
                            Image(systemName: symbol)
                                .font(.system(size: 20, weight: .semibold))
                                .foregroundStyle(reach.tint)
                                .contentTransition(.symbolEffect(.replace))
                                .accessibilityHidden(true)
                        } else {
                            ProgressView().controlSize(.small)
                        }
                        Text(title(reach))
                            .font(.system(size: 24, weight: .bold))
                            .tracking(-0.3)
                            .foregroundStyle(Palette.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let text = detail(reach) {
                        Text(text).font(.system(size: 13)).foregroundStyle(Palette.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    actions(reach).padding(.top, 8)
                }
            }
            .accessibilityElement(children: .contain)
            Spacer(minLength: 0)
        }
        .card(padding: 18, lifted: reach == .connected)
        .overlay(
            RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous)
                .strokeBorder(reach == .connected ? Palette.action.opacity(0.6) : .clear, lineWidth: 1.5)
        )
        .animation(Motion.standard, value: reach)
    }

    private func title(_ reach: Reachability) -> String {
        switch reach {
        case .cantStart: "MacRemote can't start"
        case .needsSetup: "Finish setting up"
        case .off: "Remote access is off"
        case .connecting: "Connecting to your relay…"
        case .unreachable: "Can't reach your relay"
        case .ready: "Ready for your iPhone"
        case .connected: "Connected"
        }
    }

    private func detail(_ reach: Reachability) -> String? {
        switch reach {
        case .cantStart: model.startupError
        case .needsSetup: "Add your relay address so your iPhone can reach this Mac from anywhere."
        case .off: "Turn it on so your paired iPhone can connect."
        case .connecting: "This usually takes a second or two."
        case .unreachable: "Your iPhone can't connect until the relay answers. MacRemote keeps trying.\(model.relayProblem.map { "\n\($0)" } ?? "")"
        case .ready: model.phones.isEmpty ? "Pair your iPhone to connect from anywhere." : "Open MacRemote on your iPhone to connect."
        case .connected: nil
        }
    }

    @ViewBuilder private func actions(_ reach: Reachability) -> some View {
        switch reach {
        case .cantStart, .connecting, .connected: EmptyView()
        case .unreachable:
            HStack(spacing: 10) {
                Button("Try Now", action: model.retryRelay).buttonStyle(.borderedProminent)
                Button("Connection Settings…", action: openSettings).buttonStyle(.bordered)
            }
            .controlSize(.large)
        case .needsSetup:
            Button("Set Up MacRemote…", action: openSetup).buttonStyle(.borderedProminent).controlSize(.large)
        case .off:
            Button("Turn On") { model.setRemoteAccess(true) }.buttonStyle(.borderedProminent).controlSize(.large)
        case .ready:
            if model.phones.isEmpty {
                Button("Pair a Phone…", action: model.pairPhone).buttonStyle(.borderedProminent).controlSize(.large)
            } else {
                Button("Pair Another Phone…", action: model.pairPhone).buttonStyle(.bordered).controlSize(.large)
            }
        }
    }
}

/// What a connected session looks like: who, how long (large, rolling digits), how, and the way to end it.
private struct LiveSession: View {
    let session: RemoteController.SessionSummary
    let disconnect: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Label(session.phoneName, systemImage: "iphone.radiowaves.left.and.right")
                    .labelStyle(LiveTitleStyle())
                    .font(.system(size: 24, weight: .bold))
                    .tracking(-0.3)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                Text("is \(session.control ? "controlling" : "viewing") this Mac")
                    .font(.system(size: 13)).foregroundStyle(Palette.inkSecondary)
            }
            TimelineView(.periodic(from: session.started, by: 1)) { context in
                Text(clock(at: context.date))
                    .font(.system(size: 38, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(Palette.ink)
                    .accessibilityLabel("Connected for \(clock(at: context.date))")
            }
            FlowChips(items: chips)
            if session.waitingForAccess {
                Label("View only until Accessibility works for MacRemote.", systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Palette.warning)
            }
            HStack(spacing: 10) {
                Button(role: .destructive, action: disconnect) {
                    Label("Disconnect", systemImage: "xmark.circle.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(Palette.dangerFill)
                .controlSize(.large)
                .help("Disconnect the phone (⌃⌥⌘D)")
            }
            .padding(.top, 4)
        }
    }

    private var chips: [(String, String)] {
        var items = [("rectangle.on.rectangle", session.showing)]
        switch session.route {
        case "directly on the local network": items.append(("wifi", "Local network"))
        case "directly over the internet": items.append(("globe", "Direct over the internet"))
        case "through a relay": items.append(("point.3.connected.trianglepath.dotted", "Through a relay"))
        default: break
        }
        return items
    }

    private func clock(at now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(session.started)))
        return seconds >= 3600 ? String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
            : String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

/// The phone's name as the live panel's heading, with the session symbol in the action color.
private struct LiveTitleStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            configuration.icon
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Palette.action)
                .symbolEffect(.variableColor.iterative, options: .repeat(3))
            configuration.title
        }
    }
}

/// Small labeled chips that wrap onto new lines when the card is narrow.
private struct FlowChips: View {
    let items: [(String, String)]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) { chipViews }
            VStack(alignment: .leading, spacing: 6) { chipViews }
        }
    }

    @ViewBuilder private var chipViews: some View {
        ForEach(items, id: \.1) { symbol, text in
            Label(text, systemImage: symbol)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Palette.inkSecondary)
                .lineLimit(1)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Palette.inset, in: Capsule())
        }
    }
}

private struct PairingCard: View {
    let link: String
    let expires: Date?
    let cancel: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 28) {
            if let image = AppModel.qrCode(link) {
                ZStack {
                    RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous)
                        .fill(Palette.inset)
                    Image(nsImage: image)
                        .interpolation(.none)
                        .resizable()
                        .frame(width: 184, height: 184)
                        .padding(12)
                        .background(.white, in: RoundedRectangle(cornerRadius: Metrics.insetRadius, style: .continuous))
                        .accessibilityLabel("Pairing code")
                }
                .frame(width: 236, height: 236)
            }
            VStack(alignment: .leading, spacing: 14) {
                Text("Pair your iPhone").font(.system(size: 24, weight: .bold)).tracking(-0.3).foregroundStyle(Palette.ink)
                VStack(alignment: .leading, spacing: 10) {
                    step(1, "On iPhone, open MacRemote from its Home Screen icon.")
                    step(2, "Tap **Scan Pairing Code** and point it at this code.")
                    step(3, "Check the codes match, then approve the phone here.")
                }
                HStack(spacing: 12) {
                    Button("Cancel", action: cancel).controlSize(.large)
                    if let expires {
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            let left = max(0, Int(expires.timeIntervalSince(context.date)))
                            HStack(spacing: 6) {
                                Image(systemName: "timer")
                                Text("\(left / 60):\(String(format: "%02d", left % 60))")
                            }
                            .font(.system(size: 12, weight: .medium).monospacedDigit())
                            .foregroundStyle(left < 60 ? Palette.warning : Palette.inkSecondary)
                            .accessibilityLabel("Code works once, for \(left / 60) minutes \(left % 60) seconds more")
                        }
                    }
                }
                .padding(.top, 4)
            }
            Spacer(minLength: 0)
        }
        .card(padding: 18)
    }

    private func step(_ number: Int, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(number)")
                .font(.system(size: 11, weight: .bold).monospacedDigit())
                .foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(Palette.actionFill, in: Circle())
            Text(text).font(.system(size: 13)).foregroundStyle(Palette.ink).fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Phones

private struct PhonesPage: View {
    @Bindable var model: AppModel

    var body: some View {
        Page(title: "Phones") {
            // With no phones yet, the page itself offers the one button.
            if !model.phones.isEmpty {
                Button(action: model.pairPhone) {
                    Label(model.pairingLink == nil ? "Pair a Phone…" : "Pairing…", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!model.hasRelay || model.pairingLink != nil)
            }
        } content: {
            if let link = model.pairingLink {
                PairingCard(link: link, expires: model.pairingExpires, cancel: model.cancelPairing)
            }
            if model.phones.isEmpty {
                VStack(spacing: 14) {
                    PhoneArt(lit: false).frame(width: 70).padding(.bottom, 8)
                    Text("Pair your first iPhone").font(.system(size: 18, weight: .semibold)).foregroundStyle(Palette.ink)
                    Text("Scan a code from the MacRemote Home Screen app, then approve it here.")
                        .font(.system(size: 13)).foregroundStyle(Palette.inkSecondary).multilineTextAlignment(.center)
                    if model.pairingLink == nil {
                        Button("Pair a Phone…", action: model.pairPhone)
                            .buttonStyle(.borderedProminent).controlSize(.large)
                            .disabled(!model.hasRelay)
                    }
                }
                .padding(.vertical, 44)
                .frame(maxWidth: .infinity)
                .card()
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 240, maximum: 320), spacing: 16)], spacing: 16) {
                    ForEach(model.phones, id: \.id) { phone in
                        PhoneCard(model: model, phone: phone, connected: model.session?.phoneId == phone.id)
                    }
                }
            }
        }
    }
}

private struct PhoneCard: View {
    let model: AppModel
    let phone: PairedPhone
    let connected: Bool
    @State private var confirming = false
    @State private var renaming = false
    @State private var newName = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ZStack(alignment: .topTrailing) {
                PhoneArt(lit: connected).rasterized().frame(height: 116)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
                .background(
                    LinearGradient(colors: [Palette.inset, Palette.inset.opacity(0.5)], startPoint: .top, endPoint: .bottom),
                    in: RoundedRectangle(cornerRadius: Metrics.insetRadius, style: .continuous)
                )
                MoreMenu(label: "Actions for \(phone.name)") { actions }
                    .padding(8)
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(phone.name)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(phone.name)
                    Spacer(minLength: 0)
                    if connected {
                        StatusBadge(symbol: "iphone.radiowaves.left.and.right", text: "Connected", tint: Palette.action)
                    } else {
                        StatusBadge(symbol: "checkmark", text: "Paired", tint: Palette.inkSecondary)
                    }
                }
                Label(phone.control ? "Can control and use files" : "View only",
                      systemImage: phone.control ? "cursorarrow.motionlines" : "eye")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.inkSecondary)
                Text(history)
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.inkSecondary)
            }
        }
        .card(padding: 14)
        .overlay(RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous)
            .strokeBorder(connected ? Palette.action.opacity(0.7) : .clear, lineWidth: 1.5))
        .hoverLift()
        .contextMenu { actions }
        .confirmationDialog("Remove \(phone.name)?", isPresented: $confirming) {
            Button("Remove", role: .destructive) { model.removePhone(phone) }
        } message: {
            Text("\(connected ? "It's disconnected now and" : "It") can't connect again until you pair it again.")
        }
        .alert("Rename this phone", isPresented: $renaming) {
            TextField("Name", text: $newName)
            Button("Rename") { model.renamePhone(phone, to: newName) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The name shows on this Mac and in the activity log.")
        }
    }

    @ViewBuilder private var actions: some View {
        if connected {
            Button("Disconnect", action: model.disconnect)
            Divider()
        }
        Button("Rename…") {
            newName = phone.name
            renaming = true
        }
        Button(phone.control ? "Make View Only" : "Allow Control") { model.setControl(phone, !phone.control) }
        Divider()
        Button("Remove…", role: .destructive) { confirming = true }
    }

    private var history: String {
        if connected { return "Connected now" }
        guard let last = phone.lastConnected else { return "Paired \(phone.pairedAt.formatted(date: .abbreviated, time: .omitted))" }
        return "Last connected \(last.formatted(date: .abbreviated, time: .shortened))"
    }
}

// MARK: - Shared Files

private struct FilesPage: View {
    @Bindable var model: AppModel
    var chooseFolder: () -> Void
    var confirmWholeMac: () -> Void
    @State private var dropping = false

    var body: some View {
        page
            .overlay {
                if dropping {
                    RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous)
                        .fill(Palette.action.opacity(0.08))
                        .strokeBorder(Palette.action, style: StrokeStyle(lineWidth: 2, dash: [7, 5]))
                        .padding(12)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            .animation(Motion.quick, value: dropping)
            .dropDestination(for: URL.self) { urls, _ in
                guard model.hasRelay else { return false }
                for url in urls { model.shareFolder(url) }
                return !urls.isEmpty
            } isTargeted: { dropping = $0 && model.hasRelay }
    }

    private var page: some View {
        Page(title: "Shared Files") {
            Menu {
                Button("Share a Folder…", action: chooseFolder)
                if !model.sharesWholeMac {
                    Divider()
                    Button("Share Whole Mac…", action: confirmWholeMac)
                }
            } label: {
                Label("Share…", systemImage: "plus")
            }
            .menuStyle(.button)
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .fixedSize()
            .disabled(!model.hasRelay)
        } content: {
            if model.sharesWholeMac {
                HStack(alignment: .top, spacing: 12) {
                    IconTile(symbol: "exclamationmark.triangle.fill", tint: Palette.warning, size: 32)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("The whole Mac is shared").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.ink)
                        Text("Phones that can control this Mac can open and add files anywhere you can. MacRemote shows a warning on the phone too.")
                            .font(.system(size: 12)).foregroundStyle(Palette.inkSecondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.warning.opacity(0.12), in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous).strokeBorder(Palette.warning.opacity(0.4)))
            }
            if model.folders.isEmpty {
                VStack(spacing: 14) {
                    ZStack {
                        Circle().fill(Palette.action.opacity(0.12)).frame(width: 84, height: 84)
                        Image(systemName: "folder.badge.plus")
                            .font(.system(size: 34, weight: .light))
                            .foregroundStyle(Palette.action)
                            .symbolRenderingMode(.hierarchical)
                    }
                    Text("No folders shared").font(.system(size: 18, weight: .semibold)).foregroundStyle(Palette.ink)
                    Text("Drag a folder here, or choose one. Phones allowed to control this Mac can browse, download and add files in it.")
                        .multilineTextAlignment(.center)
                        .font(.system(size: 13)).foregroundStyle(Palette.inkSecondary)
                    Button("Share a Folder…", action: chooseFolder)
                        .buttonStyle(.borderedProminent).controlSize(.large)
                        .disabled(!model.hasRelay)
                }
                .padding(.vertical, 40)
                .frame(maxWidth: .infinity)
                .card()
            } else {
                SettingsGroup(title: "Shared", footer: "Phones allowed to control this Mac can browse, download and add files here. Drag a folder onto this page to share it.") {
                    ForEach(model.folders, id: \.id) { folder in
                        SettingsRow(title: folder.isWholeMac ? "Whole Mac" : folder.name,
                                    detail: folder.isWholeMac ? "Every file you can open" : (folder.path as NSString).abbreviatingWithTildeInPath,
                                    symbol: folder.isWholeMac ? "internaldrive.fill" : "folder.fill",
                                    symbolTint: folder.isWholeMac ? Palette.warning : Palette.action) {
                            MoreMenu(label: "Actions for \(folder.isWholeMac ? "Whole Mac" : folder.name)") { actions(for: folder) }
                        }
                        .rowHover()
                        .contextMenu { actions(for: folder) }
                    }
                }
            }
        }
    }
}

private extension FilesPage {
    @ViewBuilder func actions(for folder: SharedFolder) -> some View {
        Button("Show in Finder") {
            let url = URL(fileURLWithPath: folder.path)
            if folder.isWholeMac { NSWorkspace.shared.open(url) } else { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        }
        Divider()
        Button("Stop Sharing", role: .destructive) { model.stopSharing(folder) }
    }
}

// MARK: - Permissions

/// Screen Recording and Accessibility, each with its state and the one action that fixes or tests it.
struct PermissionRows: View {
    @Bindable var model: AppModel

    var body: some View {
        SettingsRow(title: "Screen Recording", detail: "Lets your phone see this Mac's screen.",
                    symbol: "rectangle.dashed.badge.record", symbolTint: model.screenAccess ? Palette.ready : Palette.warning) {
            HStack(spacing: 10) {
                state(ok: model.screenAccess, text: model.screenAccess ? "Allowed" : "Needed")
                if !model.screenAccess { Button("Allow…", action: model.requestScreenAccess) }
            }
        }
        SettingsRow(title: "Accessibility", detail: accessibilityDetail,
                    symbol: "cursorarrow.click.2", symbolTint: accessibilityOK ? Palette.ready : Palette.warning) {
            HStack(spacing: 10) {
                state(ok: accessibilityOK, text: accessibilityWord)
                if let title = accessibilityActionTitle {
                    Button(title) {
                        if model.accessibility == .allowed { model.testControl() } else { model.requestAccessibility() }
                    }
                }
            }
        }
    }

    private func state(ok: Bool, text: String) -> some View {
        StatusBadge(symbol: ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill", text: text, tint: ok ? Palette.ready : Palette.warning)
    }

    private var accessibilityOK: Bool { model.accessibility == .allowed || model.accessibility == .works }

    private var accessibilityDetail: String {
        model.accessibility == .ignored ? CapabilityProbe.staleAccessMessage
            : "Lets a phone with control click and type. Without it, phones can only view."
    }

    private var accessibilityWord: String {
        switch model.accessibility {
        case .missing: "Needed"
        case .allowed: "Allowed"
        case .works: "Working"
        case .ignored: "Not working"
        }
    }

    private var accessibilityActionTitle: String? {
        switch model.accessibility {
        case .missing, .ignored: "Open Settings…"
        case .allowed: "Test"
        case .works: nil
        }
    }
}
