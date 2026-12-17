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
    /// dropping its events, when the entry was made for an earlier build.
    static func controlWorks() -> Bool {
        guard AXIsProcessTrusted() else { return false }
        return PointerCheck(location: { CGEvent(source: nil)?.location ?? .zero }, move: { point in
            CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap)
        }).works()
    }

    /// The same, for a phone that's connecting: a failure counts only if it lasts, since it ends in a warning.
    @MainActor static func controlWorksSoon() async throws -> Bool {
        for attempt in 0..<4 {
            if attempt > 0 { try await Task.sleep(for: .milliseconds(400)) }
            if controlWorks() { return true }
            if !AXIsProcessTrusted() { return false }
        }
        return false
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
