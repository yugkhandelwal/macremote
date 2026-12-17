import AppKit
import Carbon.HIToolbox
import ScreenCaptureKit
import SwiftUI

/// Test mode with screenshots on: draw controls as in the active window, since the test copy runs in the background.
struct ScreenshotAppearance: ViewModifier {
    static let enabled = AppSettings.testMode && ProcessInfo.processInfo.environment["MACREMOTE_SNAPSHOT"]?.isEmpty == false
    func body(content: Content) -> some View {
        if Self.enabled { content.environment(\.controlActiveState, .key) } else { content }
    }
}

extension Notification.Name {
    /// Test mode: jump the setup assistant to a step, for screenshots.
    static let macRemoteTestStep = Notification.Name("MacRemoteTestStep")
}

@main
@MainActor
final class MacRemoteApp: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    private var model: AppModel!
    private var mainWindow: NSWindow?
    private let navigation = MainNavigation()
    private var setupWindow: NSWindow?
    private var statusItem: NSStatusItem?
    private var observer: Task<Void, Never>?
    private let banner = SessionBanner()

    static func main() {
        let app = NSApplication.shared
        let delegate = MacRemoteApp()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // One copy at a time: a second one (say, from Xcode while the installed app runs) hands over and quits.
        if !AppSettings.testMode, let other = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
            .first(where: { $0 != NSRunningApplication.current }) {
            other.activate()
            NSApplication.shared.terminate(nil)
            return
        }
        buildMainMenu()
        // Test mode: MACREMOTE_APPEARANCE=light or dark forces an appearance, for screenshots of both.
        if AppSettings.testMode, let name = ProcessInfo.processInfo.environment["MACREMOTE_APPEARANCE"] {
            NSApplication.shared.appearance = NSAppearance(named: name == "dark" ? .darkAqua : .aqua)
        }
        model = AppModel()
        model.approvePairing = { [weak self] name, code in await self?.askToPair(name, code: code) }
        // First run shows only the setup assistant; the main window and menu bar item follow when it's done.
        if model.settings.finishedSetup {
            installMenuBar()
            showMain()
        } else {
            showSetup()
        }
        if model.hasRelay, model.settings.startRemoteAccessAtLaunch || AppSettings.testMode { model.setRemoteAccess(true) }
        watchModel()
        if !AppSettings.testMode { Task { await model.watchForUpdates() } }
        if AppSettings.testMode, let folder = ProcessInfo.processInfo.environment["MACREMOTE_SNAPSHOT"] { followTestCommands(in: folder) }
    }

    /// Test mode only: follows commands written to `<folder>/cmd`, one per line, so screenshots for the docs
    /// and layout checks can be made without clicking. Commands: `activate`, `open home|phones|files|settings|setup`, `step N`,
    /// `pair`, `cancelpair`, `access`, `rename NAME`, `disconnect`, `removeall`, `share PATH`, `shot NAME home|settings|setup`, `shotwin NAME WINDOW-ID`. Writes `<folder>/ack` after each batch.
    private func followTestCommands(in folder: String) {
        let commands = URL(fileURLWithPath: folder).appendingPathComponent("cmd")
        Task {
            var batch = 0
            while true {
                try? await Task.sleep(for: .milliseconds(400))
                guard let text = try? String(contentsOf: commands, encoding: .utf8) else { continue }
                try? FileManager.default.removeItem(at: commands)
                for line in text.split(separator: "\n") {
                    let words = line.split(separator: " ", maxSplits: 2).map(String.init)
                    switch words.first {
                    case "open":
                        switch words.dropFirst().first {
                        case "settings": showSettings()
                        case "setup": showSetup()
                        case "phones": navigation.page = .phones; showMain()
                        case "files": navigation.page = .files; showMain()
                        default: navigation.page = .overview; showMain()
                        }
                    case "step": NotificationCenter.default.post(name: .macRemoteTestStep, object: Int(words.last ?? ""))
                    case "activate":
                        NSApplication.shared.setActivationPolicy(.regular)
                        NSApplication.shared.activate(ignoringOtherApps: true)
                    case "relay": if words.count > 1 { model.settings.serverURL = words[1] }   // display only; not applied
                    case "pair": model.pairPhone()
                    case "cancelpair": model.cancelPairing()
                    case "access": if let phone = model.phones.first(where: { $0.id == model.session?.phoneId }) ?? model.phones.first { model.setControl(phone, !phone.control) }
                    case "rename": if let phone = model.phones.first(where: { $0.id == model.session?.phoneId }) ?? model.phones.first, words.count > 1 { model.renamePhone(phone, to: words.dropFirst().joined(separator: " ")) }
                    case "disconnect": model.disconnect()
                    case "removeall": for phone in model.phones { model.removePhone(phone) }
                    case "share": if words.count > 1 { model.shareFolder(URL(fileURLWithPath: words.dropFirst().joined(separator: " "))) }
                    case "shotwin" where words.count == 3:
                        await capture(windowID: CGWindowID(words[2]) ?? 0, to: "\(folder)/\(words[1]).png")
                    case "shot" where words.count == 3:
                        let window = words[2] == "setup" ? setupWindow : words[2] == "banner" ? NSApp.windows.first { $0 is NSPanel && $0.isVisible } : mainWindow
                        window?.makeFirstResponder(nil)
                        try? await Task.sleep(for: .milliseconds(700))
                        await capture(window, to: "\(folder)/\(words[1]).png")
                    default: break
                    }
                    try? await Task.sleep(for: .milliseconds(300))
                }
                batch += 1
                try? "\(batch)".write(toFile: "\(folder)/ack", atomically: true, encoding: .utf8)
            }
        }
    }

    /// Captures one window as the system draws it, shadow included, using ScreenCaptureKit.
    private func capture(_ window: NSWindow?, to path: String) async {
        guard let window else { return }
        await capture(windowID: CGWindowID(window.windowNumber), to: path)
    }

    private func capture(windowID: CGWindowID, to path: String) async {
        guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
              let shared = content.windows.first(where: { $0.windowID == windowID }) else {
            // Without Screen Recording the app can still draw its own window, though without glass or shadows.
            guard let view = NSApp.window(withWindowNumber: Int(windowID))?.contentView?.superview,
                  let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return print("capture failed: \(path)") }
            view.cacheDisplay(in: view.bounds, to: image)
            try? image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            return
        }
        let filter = SCContentFilter(desktopIndependentWindow: shared)
        let configuration = SCStreamConfiguration()
        configuration.width = Int(filter.contentRect.width * CGFloat(filter.pointPixelScale))
        configuration.height = Int(filter.contentRect.height * CGFloat(filter.pointPixelScale))
        configuration.showsCursor = false
        configuration.ignoreShadowsSingleWindow = false
        configuration.shouldBeOpaque = false
        guard let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration),
              let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            print("capture failed: \(path)")
            return
        }
        try? data.write(to: URL(fileURLWithPath: path))
    }

    // MARK: Windows

    private func showMain() {
        if mainWindow == nil {
            let view = HomeView(model: model, navigation: navigation,
                                openSetup: { [weak self] in self?.showSetup() },
                                chooseFolder: { [weak self] in self?.chooseFolder() },
                                confirmWholeMac: { [weak self] in self?.confirmWholeMac() })
                .modifier(ScreenshotAppearance())
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = "MacRemote"
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.styleMask.insert(.fullSizeContentView)
            window.setContentSize(NSSize(width: 960, height: 700))
            window.delegate = self
            window.isReleasedWhenClosed = false
            window.center()
            window.setFrameAutosaveName("MacRemoteMainWindow")
            mainWindow = window
        }
        present(mainWindow)
    }

    /// Settings is a page in the main window, not a window of its own.
    private func showSettings() {
        navigation.page = .settings
        showMain()
    }

    private func showSetup() {
        if setupWindow == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SetupView(
                model: model, finish: { [weak self] in self?.finishSetup() }).modifier(ScreenshotAppearance())))
            window.title = "Set Up MacRemote"
            window.styleMask.remove(.resizable)
            window.styleMask.remove(.miniaturizable)
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            setupWindow = window
        }
        present(setupWindow)
    }

    private func finishSetup() {
        model.settings.finishedSetup = true
        if statusItem == nil { installMenuBar() }
        showMain()
        setupWindow?.close()
        setupWindow = nil
    }

    private func present(_ window: NSWindow?) {
        NSApplication.shared.setActivationPolicy(.regular)
        window?.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate()
    }

    func applicationWillTerminate(_ notification: Notification) { model.remote?.prepareToQuit() }

    func windowWillClose(_ notification: Notification) {
        // Closing setup before it's finished quits: there's nothing to run in the background yet.
        if let window = notification.object as? NSWindow, window === setupWindow, !model.settings.finishedSetup {
            NSApplication.shared.terminate(nil)
            return
        }
        guard (notification.object as? NSWindow) === mainWindow, model.settings.keepRunningInMenuBar else { return }
        // Leave the Dock while only the menu bar item remains.
        DispatchQueue.main.async {
            if !(NSApplication.shared.windows.contains { $0.isVisible && $0.styleMask.contains(.titled) }) {
                NSApplication.shared.setActivationPolicy(.accessory)
            }
        }
    }

    // MARK: Questions for the owner

    private func askToPair(_ name: String, code: String) async -> Bool? {
        // During setup the question belongs on the setup window; otherwise on the main window.
        if setupWindow?.isVisible != true { showMain() }
        guard let window = setupWindow?.isVisible == true ? setupWindow : mainWindow else { return nil }
        let alert = NSAlert()
        let spaced = "\(code.prefix(3)) \(code.suffix(3))"
        alert.messageText = "Pair “\(name)” with this Mac?"
        alert.informativeText = "Check that your phone shows the same code. If it doesn't, or you didn't just scan the pairing code, click Don't Pair.\n\nA paired phone can connect from anywhere while remote access is on and see your screen. With control, it can also click, type and use files in shared folders. You can remove it at any time."
        let codeLabel = NSTextField(labelWithString: spaced)
        codeLabel.font = .monospacedDigitSystemFont(ofSize: 34, weight: .semibold)
        codeLabel.alignment = .center
        codeLabel.setAccessibilityLabel("Pairing code \(code.map(String.init).joined(separator: " "))")
        codeLabel.frame = NSRect(x: 0, y: 0, width: 260, height: 44)
        alert.accessoryView = codeLabel
        alert.addButton(withTitle: "Allow Control")
        alert.addButton(withTitle: "View Only")
        alert.addButton(withTitle: "Don't Pair")
        NSApplication.shared.requestUserAttention(.criticalRequest)
        // Closed from code when the phone stops waiting, so a stale question never blocks the next one.
        let response = await withTaskCancellationHandler {
            await alert.beginSheetModal(for: window)
        } onCancel: {
            Task { @MainActor in window.endSheet(alert.window, returnCode: .abort) }
        }
        switch response {
        case .alertFirstButtonReturn: return true
        case .alertSecondButtonReturn: return false
        default: return nil
        }
    }

    private func chooseFolder() {
        guard let window = mainWindow else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Share"
        panel.message = "Phones allowed to control this Mac will be able to browse, download and add files in this folder."
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            self?.model.shareFolder(url)
        }
    }

    private func confirmWholeMac() {
        guard let window = mainWindow else { return }
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = "Share the whole Mac with your phones?"
        alert.informativeText = "Phones allowed to control this Mac will be able to browse, download and add files anywhere you can, including documents and photos. Hidden files stay hidden, and macOS may ask before MacRemote opens some folders. MacRemote shows a warning here and on the phone while it's shared."
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Share Whole Mac")
        alert.buttons[1].hasDestructiveAction = true
        alert.beginSheetModal(for: window) { [weak self] response in
            if response == .alertSecondButtonReturn { self?.model.shareWholeMac() }
        }
    }

    /// The app, Edit and Window menus, so ⌘, ⌘Q, ⌘W and copy and paste in text fields work.
    private func buildMainMenu() {
        let main = NSMenu()
        let app = NSMenu()
        app.addItem(withTitle: "About MacRemote", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(item("Settings…", #selector(menuSettings), key: ","))
        app.addItem(.separator())
        app.addItem(withTitle: "Hide MacRemote", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(.separator())
        app.addItem(withTitle: "Quit MacRemote", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let window = NSMenu(title: "Window")
        window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        window.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        for (title, submenu) in [("MacRemote", app), ("Edit", edit), ("Window", window)] {
            let holder = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            holder.submenu = submenu
            main.addItem(holder)
        }
        NSApplication.shared.mainMenu = main
        NSApplication.shared.windowsMenu = window
    }

    // MARK: Menu bar

    private func installMenuBar() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
        updateMenuBarIcon()
    }

    /// Re-renders the menu bar icon whenever the connection state changes.
    private func watchModel() {
        observer = Task { [weak self] in
            while !Task.isCancelled {
                await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                    withObservationTracking {
                        _ = self?.model.state
                        _ = self?.model.session
                        _ = self?.model.relayProblem
                    } onChange: { continuation.resume() }
                }
                self?.updateMenuBarIcon()
                self?.updateBanner()
            }
        }
    }

    /// While a phone is connected, a small banner on every screen says so, with a way to end it, and
    /// ⌃⌥⌘D ends it from anywhere. Someone sitting at the Mac should always know and be able to stop it.
    private func updateBanner() {
        guard let session = model.session else {
            banner.hide()
            return
        }
        if banner.show(session, onDisconnect: { [weak self] in self?.model.disconnect() }) { model.remote?.refreshPicture() }
    }

    private func updateMenuBarIcon() {
        guard let button = statusItem?.button else { return }
        let (symbol, label): (String, String) = if let session = model.session {
            ("iphone.radiowaves.left.and.right", "\(session.phoneName) is connected")
        } else {
            switch model.state {
            case .off: ("laptopcomputer.slash", "Remote access is off")
            case .connecting: model.relayProblem == nil ? ("laptopcomputer", "Connecting") : ("laptopcomputer.trianglebadge.exclamationmark", "Can't reach your relay")
            case .ready, .inSession: ("laptopcomputer.and.iphone", "Ready for your iPhone")
            }
        }
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "MacRemote: \(label)")
            ?? NSImage(systemSymbolName: "laptopcomputer", accessibilityDescription: "MacRemote: \(label)")
        button.image?.isTemplate = true
        button.toolTip = "MacRemote: \(label)"
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let summary: String = if let session = model.session {
            "\(session.phoneName) is \(session.control ? "controlling" : "viewing") this Mac"
        } else {
            switch model.state {
            case .off: "Remote access is off"
            case .connecting: model.relayProblem == nil ? "Connecting to your relay…" : "Can't reach your relay"
            case .ready, .inSession: "Ready for your iPhone"
            }
        }
        let header = NSMenuItem()
        let headerView = NSHostingView(rootView: MenuStatusHeader(reachability: Reachability(model), title: summary,
                                                                  detail: model.session.map { "Showing \($0.showing)" }))
        headerView.frame.size = headerView.fittingSize
        header.view = headerView
        header.setAccessibilityLabel(summary)
        menu.addItem(header)
        if let session = model.session {
            menu.addItem(item("Disconnect \(session.phoneName)", #selector(menuDisconnect)))
        }
        if let watch = model.watch {
            let watching = menu.addItem(withTitle: "Watching the screen for \(watch.phoneName)", action: nil, keyEquivalent: "")
            watching.image = NSImage(systemSymbolName: "eye", accessibilityDescription: nil)
            watching.isEnabled = false
            menu.addItem(item("Stop Watching", #selector(menuStopWatching)))
        }
        if model.sharesWholeMac {
            let warning = menu.addItem(withTitle: "Whole Mac shared with phones", action: nil, keyEquivalent: "")
            warning.image = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: nil)
            warning.isEnabled = false
        }
        menu.addItem(.separator())
        let toggle = item("Remote Access", #selector(menuToggle))
        toggle.state = model.isOn ? .on : .off
        toggle.isEnabled = model.hasRelay
        menu.addItem(toggle)
        let pair = item("Pair a Phone…", #selector(menuPair))
        pair.isEnabled = model.hasRelay
        menu.addItem(pair)
        menu.addItem(.separator())
        menu.addItem(item("Open MacRemote", #selector(menuOpen)))
        menu.addItem(item("Settings…", #selector(menuSettings), key: ","))
        menu.addItem(item("Activity Log", #selector(menuLog)))
        menu.addItem(.separator())
        menu.addItem(item("Quit MacRemote", #selector(menuQuit), key: "q"))
    }

    private func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    @objc private func menuDisconnect() { model.disconnect() }
    @objc private func menuStopWatching() { model.remote?.stopWatching() }
    @objc private func menuToggle() { model.setRemoteAccess(!model.isOn) }
    @objc private func menuPair() {
        showMain()
        model.pairPhone()
    }
    @objc private func menuOpen() { showMain() }
    @objc private func menuSettings() { showSettings() }
    @objc private func menuLog() { model.openLog() }
    @objc private func menuQuit() { NSApplication.shared.terminate(nil) }
}

/// What the banner says, kept outside the view so an update doesn't restart its motion.
@MainActor
@Observable
private final class BannerState {
    var name = ""
    var control = false
    /// Set for each new session: the banner opens wide once, then shrinks.
    var session: Date?
}

/// The banner shown at the top of the screen during a session, plus the ⌃⌥⌘D shortcut that ends it.
@MainActor
final class SessionBanner {
    private var panel: NSPanel?
    private let state = BannerState()
    private var onDisconnect: () -> Void = {}
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private static weak var current: SessionBanner?

    /// Returns true when the banner has just opened and must be taken out of the picture.
    func show(_ session: RemoteController.SessionSummary, onDisconnect: @escaping () -> Void) -> Bool {
        self.onDisconnect = onDisconnect
        let isNew = panel?.isVisible != true || state.session != session.started
        let resized = state.name != session.phoneName || state.control != session.control
        state.name = session.phoneName
        state.control = session.control
        state.session = session.started
        registerHotKey()
        guard isNew || resized else { return false }
        // The panel keeps the wide banner's size throughout; its empty parts are clear and let clicks through.
        let size = NSHostingView(rootView: SessionBannerView(state: state, startsOpen: true) {}).fittingSize
        let panel = panel ?? makePanel()
        if isNew {
            panel.contentView = NSHostingView(rootView: SessionBannerView(state: state, startsOpen: true) { [weak self] in self?.onDisconnect() }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top))
        }
        if let screen = NSScreen.main, isNew || panel.frame.width < size.width {
            let frame = screen.visibleFrame
            panel.setFrame(NSRect(x: frame.midX - size.width / 2, y: frame.maxY - size.height - 4, width: size.width, height: size.height),
                           display: true)
        }
        if isNew {
            panel.orderFrontRegardless()
            PrivateWindows.add(panel)
        }
        self.panel = panel
        return isNew
    }

    func hide() {
        if let panel { PrivateWindows.remove(panel) }
        panel?.orderOut(nil)
        unregisterHotKey()
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        // Keep the banner out of the picture sent to the phone.
        panel.sharingType = .none
        return panel
    }

    private func registerHotKey() {
        guard hotKey == nil else { return }
        SessionBanner.current = self
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { SessionBanner.current?.onDisconnect() } }
            return noErr
        }, 1, &spec, nil, &handler)
        RegisterEventHotKey(UInt32(kVK_ANSI_D), UInt32(cmdKey | optionKey | controlKey),
                            EventHotKeyID(signature: OSType(0x4D52_4D44), id: 1), GetApplicationEventTarget(), 0, &hotKey)
    }

    private func unregisterHotKey() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let handler { RemoveEventHandler(handler) }
        hotKey = nil
        handler = nil
    }
}

/// The floating banner during a session, on Liquid Glass. It opens wide so it's noticed, then shrinks to a live dot
/// and the phone's name; pointing at it brings back Disconnect.
private struct SessionBannerView: View {
    let state: BannerState
    let disconnect: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var open: Bool
    @State private var hovering = false
    @State private var pulse = false
    /// The first wide showing is over.
    @State private var greeted = false

    init(state: BannerState, startsOpen: Bool, disconnect: @escaping () -> Void) {
        self.state = state
        self.disconnect = disconnect
        _open = State(initialValue: startsOpen)
    }

    var body: some View {
        HStack(spacing: open ? 10 : 7) {
            ZStack {
                Circle().fill(Palette.danger.opacity(0.35)).frame(width: 16, height: 16)
                    .scaleEffect(pulse ? 1.2 : 0.6).opacity(pulse ? 0 : 1)
                Circle().fill(Palette.danger).frame(width: 8, height: 8)
            }
            .frame(width: 16, height: 16)
            .accessibilityHidden(true)
            if open {
                VStack(alignment: .leading, spacing: 0) {
                    Text(sentence).font(.system(size: 13, weight: .semibold))
                    Text("⌃⌥⌘D ends it from anywhere").font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
                }
                .transition(.opacity)
                Button("Disconnect", action: disconnect)
                    .buttonStyle(.borderedProminent)
                    .tint(Palette.dangerFill)
                    .controlSize(.small)
                    .help("Disconnect the phone (⌃⌥⌘D)")
                    .transition(.opacity)
            } else {
                Text(state.name).font(.system(size: 12, weight: .semibold)).lineLimit(1).frame(maxWidth: 160).fixedSize()
                    .transition(.opacity)
            }
        }
        .padding(.leading, open ? 12 : 8)
        .padding(.trailing, open ? 8 : 12)
        .padding(.vertical, open ? 7 : 4)
        .floatingGlass(in: Capsule())
        .glassGroup()
        .contentShape(Capsule())
        .onHover { hovering = $0 }
        .padding(10)
        .fixedSize()
        .accessibilityElement(children: open ? .contain : .ignore)
        .accessibilityLabel(sentence)
        .accessibilityAction(named: "Disconnect", disconnect)
        // Pointing at it opens it at once. It shrinks 5 seconds after a session starts, or a moment after the pointer leaves.
        .task(id: hovering) {
            if hovering {
                greeted = true
                return setOpen(true)
            }
            try? await Task.sleep(for: .seconds(greeted ? 1 : 5))
            guard !Task.isCancelled else { return }
            greeted = true
            setOpen(false)
        }
        .onAppear {
            guard !reduceMotion else { return }
            // Three pulses to draw the eye when the banner appears, then a steady dot.
            withAnimation(.easeOut(duration: 1.4).repeatCount(3, autoreverses: false)) { pulse = true }
        }
    }

    private var sentence: String { "\(state.name) is \(state.control ? "controlling" : "viewing") this Mac" }

    private func setOpen(_ value: Bool) {
        withAnimation(Motion.pick(Motion.standard, reduce: reduceMotion)) { open = value }
    }
}

/// The top of the menu bar menu: the same glyph, the state in its color, and the session detail.
private struct MenuStatusHeader: View {
    let reachability: Reachability
    let title: String
    let detail: String?

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle().fill(reachability.tint.opacity(0.18)).frame(width: 32, height: 32)
                Image(systemName: reachability.symbol ?? "laptopcomputer")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(reachability.tint)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Text(detail ?? reachability.word).font(.system(size: 11, weight: .medium))
                    .foregroundStyle(detail == nil ? reachability.tint : .secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(width: 280)
        .accessibilityElement(children: .combine)
    }
}
