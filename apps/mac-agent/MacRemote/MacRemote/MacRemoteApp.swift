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
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 760, height: 360))
        let title = NSTextField(labelWithString: "MacRemote")
        title.font = .boldSystemFont(ofSize: 28)
        title.frame = NSRect(x: 24, y: 300, width: 420, height: 36)
        content.addSubview(title)

        let subtitle = NSTextField(labelWithString: "Phase 4 · Use your Mac from anywhere · \(Self.buildTime)")
        subtitle.frame = NSRect(x: 24, y: 276, width: 420, height: 22)
        content.addSubview(subtitle)

        status.font = .systemFont(ofSize: 13)
        status.frame = NSRect(x: 24, y: 232, width: 440, height: 40)
        content.addSubview(status)

        for (button, frame, action) in [
            (accessButton, NSRect(x: 24, y: 186, width: 214, height: 36), #selector(toggleAccess)),
            (pairButton, NSRect(x: 250, y: 186, width: 214, height: 36), #selector(pairPhone)),
            (disconnectButton, NSRect(x: 24, y: 146, width: 214, height: 32), #selector(disconnect)),
            (removeButton, NSRect(x: 384, y: 106, width: 80, height: 32), #selector(removePhone))
        ] {
            button.target = self
            button.action = action
            button.frame = frame
            content.addSubview(button)
        }
        accessButton.bezelColor = .controlAccentColor

        let phonesLabel = NSTextField(labelWithString: "Paired phones")
        phonesLabel.frame = NSRect(x: 24, y: 112, width: 110, height: 20)
        content.addSubview(phonesLabel)
        phonesMenu.frame = NSRect(x: 132, y: 108, width: 248, height: 28)
        content.addSubview(phonesMenu)

        let checks: [(String, Selector)] = [
            ("Check Screen Capture", #selector(checkCapture)), ("Check Accessibility", #selector(checkAccessibility)),
            ("Check H.264 Encoder", #selector(checkEncoder))
        ]
        for (index, (name, action)) in checks.enumerated() {
            let button = NSButton(title: name, target: self, action: action)
            button.controlSize = .small
            button.frame = NSRect(x: 24 + index * 148, y: 54, width: 144, height: 26)
            content.addSubview(button)
        }

        let note = NSTextField(wrappingLabelWithString: "Only phones you pair can connect. Control needs your Accessibility permission. Closing this window turns remote access off.")
        note.font = .systemFont(ofSize: 11)
        note.textColor = .secondaryLabelColor
        note.frame = NSRect(x: 24, y: 12, width: 440, height: 32)
        content.addSubview(note)

        qrView.frame = NSRect(x: 510, y: 110, width: 210, height: 210)
        content.addSubview(qrView)
        qrCaption.font = .systemFont(ofSize: 12)
        qrCaption.alignment = .center
        qrCaption.frame = NSRect(x: 490, y: 60, width: 250, height: 44)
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
            for control in [accessButton, pairButton, disconnectButton, removeButton, phonesMenu] as [NSControl] { control.isEnabled = false }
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
        status.stringValue = CapabilityProbe.checkAccessibility()
            ? "Accessibility permission granted"
            : "Accessibility permission needed in System Settings"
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
