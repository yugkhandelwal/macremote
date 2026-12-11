import AppKit
import CoreImage.CIFilterBuiltins

@main
@MainActor
final class MacRemoteApp: NSObject, NSApplicationDelegate {
    private var window: NSWindow!
    private let status = NSTextField(labelWithString: "Ready")
    private let share = ShareController()
    private let shareButton = NSButton(title: "Start Screen Sharing", target: nil, action: nil)
    private let qrView = NSImageView()
    private let linkLabel = NSTextField(wrappingLabelWithString: "")

    static func main() {
        let app = NSApplication.shared
        let delegate = MacRemoteApp()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 760, height: 300))
        let title = NSTextField(labelWithString: "MacRemote")
        title.font = .boldSystemFont(ofSize: 28)
        title.frame = NSRect(x: 24, y: 240, width: 420, height: 36)
        content.addSubview(title)

        let subtitle = NSTextField(labelWithString: "Phase 2 · Use your Mac from your phone")
        subtitle.frame = NSRect(x: 24, y: 215, width: 420, height: 24)
        content.addSubview(subtitle)

        status.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        status.frame = NSRect(x: 24, y: 185, width: 430, height: 24)
        content.addSubview(status)

        let capture = NSButton(title: "Check Screen Capture", target: self, action: #selector(checkCapture))
        capture.frame = NSRect(x: 24, y: 93, width: 180, height: 32)
        content.addSubview(capture)

        let accessibility = NSButton(title: "Check Accessibility", target: self, action: #selector(checkAccessibility))
        accessibility.frame = NSRect(x: 220, y: 93, width: 180, height: 32)
        content.addSubview(accessibility)

        let pointer = NSButton(title: "Test Pointer Event", target: self, action: #selector(testPointer))
        pointer.frame = NSRect(x: 24, y: 52, width: 180, height: 32)
        content.addSubview(pointer)

        let encoder = NSButton(title: "Check H.264 Encoder", target: self, action: #selector(checkEncoder))
        encoder.frame = NSRect(x: 220, y: 52, width: 180, height: 32)
        content.addSubview(encoder)

        let webRTC = NSButton(title: "Test Pattern Demo", target: self, action: #selector(startWebRTCDemo))
        webRTC.frame = NSRect(x: 24, y: 18, width: 180, height: 32)
        content.addSubview(webRTC)

        shareButton.target = self
        shareButton.action = #selector(toggleSharing)
        shareButton.bezelColor = .controlAccentColor
        shareButton.frame = NSRect(x: 24, y: 138, width: 376, height: 36)
        content.addSubview(shareButton)

        let note = NSTextField(labelWithString: "A phone can control this Mac only if you allow it.")
        note.font = .systemFont(ofSize: 11)
        note.textColor = .secondaryLabelColor
        note.frame = NSRect(x: 220, y: 21, width: 260, height: 20)
        content.addSubview(note)

        qrView.frame = NSRect(x: 510, y: 70, width: 210, height: 210)
        content.addSubview(qrView)
        linkLabel.font = .systemFont(ofSize: 11)
        linkLabel.isSelectable = true
        linkLabel.alignment = .center
        linkLabel.frame = NSRect(x: 490, y: 14, width: 250, height: 48)
        content.addSubview(linkLabel)
        configureSharing()

        window = NSWindow(
            contentRect: content.bounds,
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "MacRemote"
        window.center()
        window.contentView = content
        window.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate(ignoringOtherApps: true)
        if ProcessInfo.processInfo.environment["MACREMOTE_DEMO_AUTOSTART"] == "1" {
            startWebRTCDemo()
        }
        if ProcessInfo.processInfo.environment["MACREMOTE_SHARE_TEST"] == "1" {
            share.start(source: SyntheticSource(), testMode: true)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    private func configureSharing() {
        share.onStatus = { [weak self] in self?.status.stringValue = $0 }
        share.onRunningChange = { [weak self] running in
            self?.shareButton.title = running ? "Stop Sharing" : "Start Screen Sharing"
        }
        share.onLink = { [weak self] link in
            self?.linkLabel.stringValue = link ?? ""
            self?.qrView.image = link.flatMap(Self.qrCode)
        }
        share.approve = { [weak self] address in
            guard let window = self?.window else { return .denied }
            let alert = NSAlert()
            alert.messageText = "Let a phone use this Mac?"
            alert.informativeText = "The device at \(address) will see everything on your main display until you stop sharing. With control, it can also click and type as you."
            alert.addButton(withTitle: "Don't Allow")
            alert.addButton(withTitle: "View Only")
            alert.addButton(withTitle: "Allow Control")
            NSApplication.shared.requestUserAttention(.criticalRequest)
            let timeout = Task { @MainActor in
                try await Task.sleep(for: .seconds(60))
                window.endSheet(alert.window, returnCode: .alertFirstButtonReturn)
            }
            defer { timeout.cancel() }
            switch await alert.beginSheetModal(for: window) {
            case .alertSecondButtonReturn: return .view
            case .alertThirdButtonReturn: return .control
            default: return .denied
            }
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

    @objc private func toggleSharing() {
        if share.isRunning {
            share.stop()
        } else {
            share.start(source: ScreenSource(), testMode: false)
        }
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

    @objc private func testPointer() {
        status.stringValue = CapabilityProbe.testPointerMove()
            ? "Sent a 1-pixel pointer move and restored its position"
            : "Accessibility permission needed before pointer test"
    }

    @objc private func checkEncoder() {
        status.stringValue = "Checking H.264 encoder…"
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result: String
            do {
                let bytes = try VideoEncodeProbe.encodeSyntheticFrame()
                result = "Encoded one 640 × 360 H.264 frame: \(bytes) bytes"
            } catch {
                result = "Encoder unavailable: \(error.localizedDescription)"
            }
            DispatchQueue.main.async { self?.status.stringValue = result }
        }
    }

    @objc private func startWebRTCDemo() {
        status.stringValue = "Starting synthetic WebRTC demo…"
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result: String
            do {
                try runLanDemo()
                result = "Synthetic WebRTC demo finished; check phone result"
            } catch {
                result = "WebRTC demo failed: \(error.localizedDescription)"
            }
            DispatchQueue.main.async { self?.status.stringValue = result }
        }
    }
}
