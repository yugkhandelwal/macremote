import AppKit
import CoreImage.CIFilterBuiltins

@main
@MainActor
final class MacRemoteApp: NSObject, NSApplicationDelegate {
    private var window: NSWindow!
    private var remote: RemoteController?
    private let status = NSTextField(wrappingLabelWithString: "Ready")
    private let accessButton = NSButton(title: "Turn On Remote Access", target: nil, action: nil)
    private let pairButton = NSButton(title: "Pair a Phone", target: nil, action: nil)
    private let disconnectButton = NSButton(title: "Disconnect", target: nil, action: nil)
    private let phonesMenu = NSPopUpButton(frame: .zero, pullsDown: false)
    private let removeButton = NSButton(title: "Remove", target: nil, action: nil)
    private let foldersMenu = NSPopUpButton(frame: .zero, pullsDown: false)
    private let addFolderButton = NSButton(title: "Share…", target: nil, action: nil)
    private let removeFolderButton = NSButton(title: "Stop", target: nil, action: nil)
    private let wholeMacWarning = NSTextField(labelWithString: "⚠︎ The whole Mac is shared: phones with control can open and add files anywhere you can.")
    private let qrView = NSImageView()
    private let qrCaption = NSTextField(wrappingLabelWithString: "")

    private static let environment = ProcessInfo.processInfo.environment
    private static let testMode = environment["MACREMOTE_SHARE_TEST"] == "1"
    /// The relay address. Set with `defaults write com.yugkhandelwal.MacRemote ServerURL https://…`.
    private static var serverURL: URL {
        let value = environment["MACREMOTE_SERVER"] ?? UserDefaults.standard.string(forKey: "ServerURL") ?? "http://127.0.0.1:8787"
        return URL(string: value) ?? URL(string: "http://127.0.0.1:8787")!
    }

    /// When this copy of the app was built, so it's easy to tell an old copy from a new one.
    private static var buildTime: String {
        let executable = Bundle.main.executableURL.flatMap { try? $0.resourceValues(forKeys: [.contentModificationDateKey]) }
        guard let date = executable?.contentModificationDate else { return "build time unknown" }
        return "Built " + date.formatted(.dateTime.day().month(.abbreviated).hour().minute())
    }

    static func main() {
        let app = NSApplication.shared
        let delegate = MacRemoteApp()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 760, height: 404))
        let title = NSTextField(labelWithString: "MacRemote")
        title.font = .boldSystemFont(ofSize: 28)
        title.frame = NSRect(x: 24, y: 344, width: 420, height: 36)
        content.addSubview(title)

        let subtitle = NSTextField(labelWithString: "Phase 5 · Use your Mac from anywhere · \(Self.buildTime)")
        subtitle.frame = NSRect(x: 24, y: 320, width: 440, height: 22)
        content.addSubview(subtitle)

        status.font = .systemFont(ofSize: 13)
        status.frame = NSRect(x: 24, y: 270, width: 440, height: 48)
        content.addSubview(status)

        for (button, frame, action) in [
            (accessButton, NSRect(x: 24, y: 230, width: 214, height: 36), #selector(toggleAccess)),
            (pairButton, NSRect(x: 250, y: 230, width: 214, height: 36), #selector(pairPhone)),
            (disconnectButton, NSRect(x: 24, y: 190, width: 214, height: 32), #selector(disconnect)),
            (removeButton, NSRect(x: 384, y: 150, width: 80, height: 32), #selector(removePhone)),
            (addFolderButton, NSRect(x: 306, y: 104, width: 76, height: 32), #selector(addFolder)),
            (removeFolderButton, NSRect(x: 384, y: 104, width: 80, height: 32), #selector(removeFolder))
        ] {
            button.target = self
            button.action = action
            button.frame = frame
            content.addSubview(button)
        }
        accessButton.bezelColor = .controlAccentColor

        let phonesLabel = NSTextField(labelWithString: "Paired phones")
        phonesLabel.frame = NSRect(x: 24, y: 156, width: 110, height: 20)
        content.addSubview(phonesLabel)
        phonesMenu.frame = NSRect(x: 132, y: 152, width: 248, height: 28)
        content.addSubview(phonesMenu)

        let foldersLabel = NSTextField(labelWithString: "Shared folders")
        foldersLabel.frame = NSRect(x: 24, y: 110, width: 110, height: 20)
        content.addSubview(foldersLabel)
        foldersMenu.frame = NSRect(x: 132, y: 106, width: 170, height: 28)
        content.addSubview(foldersMenu)
        addFolderButton.toolTip = "Let phones with control see and add files in a folder"
        removeFolderButton.toolTip = "Stop sharing the selected folder"
        wholeMacWarning.font = .boldSystemFont(ofSize: 11)
        wholeMacWarning.textColor = .systemRed
        wholeMacWarning.frame = NSRect(x: 24, y: 84, width: 460, height: 16)
        content.addSubview(wholeMacWarning)

        let checks: [(String, Selector)] = [
            ("Check Screen Capture", #selector(checkCapture)), ("Check Accessibility", #selector(checkAccessibility)),
            ("Check H.264 Encoder", #selector(checkEncoder)), ("Activity Log", #selector(openLog))
        ]
        for (index, (name, action)) in checks.enumerated() {
            let button = NSButton(title: name, target: self, action: action)
            button.controlSize = .small
            button.frame = NSRect(x: 24 + index * 148, y: 54, width: 144, height: 26)
            content.addSubview(button)
        }

        let note = NSTextField(wrappingLabelWithString: "Only phones you pair can connect. Phones with control can also use files in shared folders. Sessions end after 30 minutes without use. Closing this window turns remote access off.")
        note.font = .systemFont(ofSize: 11)
        note.textColor = .secondaryLabelColor
        note.frame = NSRect(x: 24, y: 12, width: 712, height: 32)
        content.addSubview(note)

        qrView.frame = NSRect(x: 510, y: 154, width: 210, height: 210)
        content.addSubview(qrView)
        qrCaption.font = .systemFont(ofSize: 12)
        qrCaption.alignment = .center
        qrCaption.frame = NSRect(x: 490, y: 104, width: 250, height: 44)
        content.addSubview(qrCaption)

        window = NSWindow(contentRect: content.bounds, styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        window.title = "MacRemote"
        window.center()
        window.contentView = content
        window.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate(ignoringOtherApps: true)

        do {
            remote = try RemoteController(server: Self.serverURL, testMode: Self.testMode)
        } catch {
            status.stringValue = "Could not create this Mac's identity: \(error.localizedDescription)"
        }
        configureRemote()
        refresh()
        if Self.testMode { remote?.turnOn() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationWillTerminate(_ notification: Notification) { remote?.turnOff() }

    private func configureRemote() {
        guard let remote else { return }
        remote.onStatus = { [weak self] message in
            self?.status.stringValue = message
            print(message)
        }
        remote.onState = { [weak self] _ in self?.refresh() }
        remote.onPairingLink = { [weak self] link in
            self?.qrView.image = link.flatMap(Self.qrCode)
            self?.qrCaption.stringValue = link == nil ? "" : "Scan with your phone's camera.\nThis code works once, for 5 minutes."
        }
        remote.approvePairing = { [weak self] name in
            guard let window = self?.window else { return nil }
            let alert = NSAlert()
            alert.messageText = "Pair “\(name)” with this Mac?"
            alert.informativeText = "A paired phone can connect from anywhere while remote access is on, and see your main display. With control, it can also click and type as you. You can remove it at any time."
            alert.addButton(withTitle: "Don't Pair")
            alert.addButton(withTitle: "View Only")
            alert.addButton(withTitle: "Allow Control")
            NSApplication.shared.requestUserAttention(.criticalRequest)
            switch await alert.beginSheetModal(for: window) {
            case .alertSecondButtonReturn: return false
            case .alertThirdButtonReturn: return true
            default: return nil
            }
        }
    }

    private func refresh() {
        guard let remote else {
            for control in [accessButton, pairButton, disconnectButton, removeButton, phonesMenu, foldersMenu, addFolderButton, removeFolderButton] as [NSControl] {
                control.isEnabled = false
            }
            return
        }
        accessButton.title = remote.isOn ? "Turn Off Remote Access" : "Turn On Remote Access"
        pairButton.isEnabled = remote.state == .ready
        if case .inSession = remote.state { disconnectButton.isEnabled = true } else { disconnectButton.isEnabled = false }
        phonesMenu.removeAllItems()
        for phone in remote.phones.phones {
            phonesMenu.addItem(withTitle: "\(phone.name) · \(phone.control ? "control" : "view only")")
            phonesMenu.lastItem?.representedObject = phone.id
        }
        if remote.phones.phones.isEmpty { phonesMenu.addItem(withTitle: "None yet") }
        phonesMenu.isEnabled = !remote.phones.phones.isEmpty
        removeButton.isEnabled = !remote.phones.phones.isEmpty
        foldersMenu.removeAllItems()
        for folder in remote.folders.all {
            foldersMenu.addItem(withTitle: folder.isWholeMac ? "⚠︎ Whole Mac" : folder.name)
            foldersMenu.lastItem?.representedObject = folder.id
            foldersMenu.lastItem?.toolTip = folder.path
        }
        if remote.folders.all.isEmpty { foldersMenu.addItem(withTitle: "None") }
        foldersMenu.isEnabled = !remote.folders.all.isEmpty
        removeFolderButton.isEnabled = !remote.folders.all.isEmpty
        wholeMacWarning.isHidden = !remote.folders.sharesWholeMac
        if remote.folders.sharesWholeMac, let index = remote.folders.all.firstIndex(where: \.isWholeMac) { foldersMenu.selectItem(at: index) }
    }

    @objc private func addFolder() {
        guard let remote else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Share"
        panel.message = "Phones allowed to control this Mac will be able to see, download and add files in this folder."
        let wholeMac = NSButton(checkboxWithTitle: "Share the whole Mac instead (every file you can open)", target: nil, action: nil)
        panel.accessoryView = wholeMac
        panel.isAccessoryViewDisclosed = true
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK else { return }
            if wholeMac.state == .on {
                DispatchQueue.main.async { self?.confirmWholeMac() }
                return
            }
            guard let url = panel.url else { return }
            do {
                let folder = try remote.folders.add(url)
                remote.log.record("Shared the folder \(folder.path)")
                self?.status.stringValue = "Sharing “\(folder.name)” with phones that have control"
            } catch {
                self?.status.stringValue = error.localizedDescription
            }
            self?.refresh()
        }
    }

    private func confirmWholeMac() {
        guard let remote, let window else { return }
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = "Share the whole Mac with your phones?"
        alert.informativeText = "Phones allowed to control this Mac will be able to browse, download and add files anywhere you can, including your documents, photos and other users' shared files. Hidden files stay hidden. macOS may ask before MacRemote opens some folders. The phone and this window show a warning while it's shared; click Stop to end it."
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Share Whole Mac")
        alert.buttons[1].hasDestructiveAction = true
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertSecondButtonReturn else { return }
            do {
                try remote.folders.addWholeMac()
                remote.log.record("Shared the whole Mac")
                self?.status.stringValue = "The whole Mac is shared with phones that have control. Click Stop to end it."
            } catch {
                self?.status.stringValue = error.localizedDescription
            }
            self?.refresh()
        }
    }

    @objc private func removeFolder() {
        guard let remote, let id = foldersMenu.selectedItem?.representedObject as? String,
              let folder = remote.folders.all.first(where: { $0.id == id }) else { return }
        try? remote.folders.remove(id: id)
        remote.log.record(folder.isWholeMac ? "Stopped sharing the whole Mac" : "Stopped sharing the folder \(folder.path)")
        status.stringValue = folder.isWholeMac ? "The whole Mac is no longer shared" : "Stopped sharing “\(folder.name)”"
        refresh()
    }

    @objc private func openLog() {
        guard let remote else { return }
        if !FileManager.default.fileExists(atPath: remote.log.file.path) { remote.log.record("Activity log opened") }
        NSWorkspace.shared.open(remote.log.file)
    }

    @objc private func toggleAccess() {
        guard let remote else { return }
        if remote.isOn { remote.turnOff() } else { remote.turnOn() }
        refresh()
    }

    @objc private func pairPhone() { remote?.startPairing() }

    @objc private func disconnect() { remote?.endSession(reason: "Disconnected") }

    @objc private func removePhone() {
        guard let remote, let id = phonesMenu.selectedItem?.representedObject as? String else { return }
        remote.removePhone(id: id)
        status.stringValue = "Removed. That phone can't connect until you pair it again."
    }

    @objc private func checkCapture() {
        status.stringValue = "Checking screen capture…"
        Task { @MainActor in
            do {
                let dimensions = try await CapabilityProbe.captureSingleFrame()
                status.stringValue = "Captured one frame: \(dimensions.width) × \(dimensions.height)"
            } catch {
                status.stringValue = "Capture unavailable: \(error.localizedDescription)"
            }
        }
    }

    @objc private func checkAccessibility() {
        if !CapabilityProbe.checkAccessibility() {
            status.stringValue = "Accessibility permission needed in System Settings"
        } else {
            status.stringValue = CapabilityProbe.controlWorks() ? "Accessibility works: the phone can control this Mac" : CapabilityProbe.staleAccessMessage
        }
    }

    @objc private func checkEncoder() {
        status.stringValue = "Checking H.264 encoder…"
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result: String
            do {
                result = "Encoded one 640 × 360 H.264 frame: \(try VideoEncodeProbe.encodeSyntheticFrame()) bytes"
            } catch {
                result = "Encoder unavailable: \(error.localizedDescription)"
            }
            DispatchQueue.main.async { self?.status.stringValue = result }
        }
    }

    private static func qrCode(_ text: String) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 8, y: 8)) else { return nil }
        let image = NSImage(size: output.extent.size)
        image.addRepresentation(NSCIImageRep(ciImage: output))
        return image
    }
}
