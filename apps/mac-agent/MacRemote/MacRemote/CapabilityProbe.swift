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
