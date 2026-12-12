import ApplicationServices
import CoreGraphics
import ScreenCaptureKit

enum CapabilityProbeError: LocalizedError {
    case noDisplay
    case noImage

    var errorDescription: String? {
        switch self {
        case .noDisplay: "No capturable display was found."
        case .noImage: "ScreenCaptureKit returned no image."
        }
    }
}

enum CapabilityProbe {
    static func checkAccessibility() -> Bool {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    /// Whether control would actually work. macOS can show MacRemote as allowed in Accessibility while
    /// dropping its events, when the entry was made for an earlier build. So post a 1-point pointer move,
    /// see whether the pointer really moved, and put it back.
    static func controlWorks() -> Bool {
        guard AXIsProcessTrusted() else { return false }
        let start = CGEvent(source: nil)?.location ?? .zero
        let probe = CGPoint(x: start.x + (start.x > 10 ? -1 : 1), y: start.y)
        CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: probe, mouseButton: .left)?.post(tap: .cghidEventTap)
        var moved = false
        for _ in 0..<20 {
            usleep(5_000)
            if let now = CGEvent(source: nil)?.location, abs(now.x - probe.x) < 0.5, abs(now.y - probe.y) < 0.5 { moved = true; break }
        }
        CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: start, mouseButton: .left)?.post(tap: .cghidEventTap)
        return moved
    }

    static let staleAccessMessage = "macOS lists MacRemote as allowed in Accessibility, but is ignoring it for this build. In System Settings › Privacy & Security › Accessibility, select MacRemote, click −, add it again with +, then reopen MacRemote."

    static func testPointerMove() -> Bool {
        guard AXIsProcessTrusted() else { return false }
        let current = CGEvent(source: nil)?.location ?? .zero
        let nearby = CGPoint(x: current.x + 1, y: current.y)
        CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: nearby, mouseButton: .left)?
            .post(tap: .cghidEventTap)
        CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: current, mouseButton: .left)?
            .post(tap: .cghidEventTap)
        return true
    }

    static func captureSingleFrame() async throws -> (width: Int, height: Int) {
        let content = try await SCShareableContent.excludingDesktopWindows(
            false, onScreenWindowsOnly: true
        )
        guard let display = content.displays.first else {
            throw CapabilityProbeError.noDisplay
        }
        let filter = SCContentFilter(display: display, excludingWindows: [])
        let configuration = SCStreamConfiguration()
        configuration.width = display.width
        configuration.height = display.height
        guard let image = try await SCScreenshotManager.captureImage(
            contentFilter: filter, configuration: configuration
        ) as CGImage? else {
            throw CapabilityProbeError.noImage
        }
        return (image.width, image.height)
    }
}
