import AppKit

@main
final class MacRemoteApp: NSObject, NSApplicationDelegate {
    private var window: NSWindow!
    private let status = NSTextField(labelWithString: "Foundation build ready")

    static func main() {
        let app = NSApplication.shared
        let delegate = MacRemoteApp()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 480, height: 255))
        let title = NSTextField(labelWithString: "MacRemote")
        title.font = .boldSystemFont(ofSize: 28)
        title.frame = NSRect(x: 24, y: 195, width: 420, height: 36)
        content.addSubview(title)

        let subtitle = NSTextField(labelWithString: "Phase 0 · Mac agent foundation")
        subtitle.frame = NSRect(x: 24, y: 170, width: 420, height: 24)
        content.addSubview(subtitle)

        status.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        status.frame = NSRect(x: 24, y: 135, width: 430, height: 24)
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

        let webRTC = NSButton(title: "Start WebRTC Demo", target: self, action: #selector(startWebRTCDemo))
        webRTC.frame = NSRect(x: 24, y: 18, width: 180, height: 32)
        content.addSubview(webRTC)

        let note = NSTextField(labelWithString: "This build does not stream your screen or accept remote input.")
        note.font = .systemFont(ofSize: 11)
        note.textColor = .secondaryLabelColor
        note.frame = NSRect(x: 220, y: 21, width: 250, height: 20)
        content.addSubview(note)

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
