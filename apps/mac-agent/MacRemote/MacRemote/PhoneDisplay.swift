import AppKit
import ScreenCaptureKit

/// Makes a phone one more display of this Mac. macOS gets a virtual display in the phone's shape, beside the others in
/// System Settings › Displays, and the phone shows that instead of the main one. It's gone when this object lets go of
/// it or the app quits, and macOS then moves its windows back to another display.
@MainActor
final class PhoneDisplay {
    /// What text needs to be readable on a phone, and what most Mac windows need to fit.
    nonisolated static let shortSide = 640.0
    nonisolated static let longestSide = 2048.0

    private let testMode: Bool
    private var display: CGVirtualDisplay?
    private var phoneId: String?
    private(set) var size = (width: 0, height: 0)
    /// Stands for the display in test mode, which never changes the real ones.
    private static let testID: CGDirectDisplayID = 777

    init(testMode: Bool) { self.testMode = testMode }

    nonisolated static var isAvailable: Bool {
        ["CGVirtualDisplay", "CGVirtualDisplayDescriptor", "CGVirtualDisplaySettings", "CGVirtualDisplayMode"].allSatisfy { NSClassFromString($0) != nil }
    }

    /// The display while it's there, or nil.
    var target: CaptureTarget? {
        guard phoneId != nil else { return nil }
        if testMode { return .display(Self.testID) }
        guard let id = display?.displayID, CGDisplayIsOnline(id) != 0 else { return nil }
        return .display(id)
    }

    var isOn: Bool { target != nil }

    func belongs(to phone: PairedPhone) -> Bool { isOn && phoneId == phone.id }

    /// The display's size in points for a picture area of the phone's, in the same shape.
    nonisolated static func points(width: Double, height: Double) -> (width: Int, height: Int)? {
        guard width.isFinite, height.isFinite, width >= 100, height >= 100, width <= 10_000, height <= 10_000 else { return nil }
        let ratio = min(2.4, max(width, height) / min(width, height))
        let short = min(max(shortSide, min(width, height)), longestSide / ratio)
        func even(_ value: Double) -> Int { Int((value / 2).rounded()) * 2 }
        let sides = (long: even(short * ratio), short: even(short))
        return width >= height ? (sides.long, sides.short) : (sides.short, sides.long)
    }

    /// Adds the display, or gives it a new shape when the phone was turned. Returns once it can be captured.
    func show(width: Double, height: Double, phone: PairedPhone) async throws -> CaptureTarget {
        guard let points = Self.points(width: width, height: height) else { throw RemoteController.Failure("Your phone didn’t send its screen size.") }
        if belongs(to: phone), points == size, let target { return target }
        if !belongs(to: phone) { hide() }
        if testMode {
            print("phone display \(points.width)x\(points.height)")
            (phoneId, size) = (phone.id, points)
            return .display(Self.testID)
        }
        let display = try display ?? Self.make(phone)
        self.display = display
        let settings = CGVirtualDisplaySettings()
        settings.hiDPI = 1
        settings.modes = [CGVirtualDisplayMode(width: UInt32(points.width), height: UInt32(points.height), refreshRate: 60)]
        guard display.apply(settings) else {
            hide()
            throw RemoteController.Failure("macOS didn’t add the display. Try again.")
        }
        (phoneId, size) = (phone.id, points)
        do {
            try await ready(display.displayID)
        } catch {
            // Only take away the display this call made; it may have been replaced meanwhile.
            if self.display === display { hide() }
            throw error
        }
        return .display(display.displayID)
    }

    func hide() {
        guard phoneId != nil || display != nil else { return }
        if testMode { print("phone display off") }
        display = nil
        phoneId = nil
        size = (0, 0)
    }

    private static func make(_ phone: PairedPhone) throws -> CGVirtualDisplay {
        let descriptor = CGVirtualDisplayDescriptor()
        descriptor.queue = .main
        descriptor.name = phone.name
        // Room to turn the phone without making another display.
        descriptor.maxPixelsWide = UInt32(longestSide) * 2
        descriptor.maxPixelsHigh = UInt32(longestSide) * 2
        descriptor.sizeInMillimeters = CGSize(width: 140, height: 140)
        // macOS remembers where a display was put by these numbers, so each phone keeps its own place.
        descriptor.vendorID = 0x4D52
        descriptor.productID = 1
        descriptor.serialNum = phone.id.utf8.reduce(2_166_136_261) { ($0 ^ UInt32($1)) &* 16_777_619 } | 1
        guard isAvailable, let display = CGVirtualDisplay(descriptor: descriptor) else {
            throw RemoteController.Failure("This version of macOS can’t use a phone as a display.")
        }
        return display
    }

    /// Waits for macOS to show the display, puts it in its sharp mode, and waits until it can be captured.
    private func ready(_ id: CGDirectDisplayID) async throws {
        for _ in 0..<50 {
            try await Task.sleep(for: .milliseconds(100))
            guard display?.displayID == id else { throw CancellationError() }
            guard CGDisplayIsOnline(id) != 0, Self.extend(id), sharpen(id) else { continue }
            let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
            if content.displays.contains(where: { $0.displayID == id }) { return }
        }
        throw RemoteController.Failure("macOS didn’t add the display. Try again.")
    }

    /// macOS may start a new display as a copy of the main one. Returns whether it's a display of its own.
    private static func extend(_ id: CGDirectDisplayID) -> Bool {
        guard CGDisplayMirrorsDisplay(id) != kCGNullDirectDisplay else { return true }
        configure { CGConfigureDisplayMirrorOfDisplay($0, id, kCGNullDirectDisplay) }
        return false
    }

    /// A new display starts with one point to a pixel, which makes everything half the size. Returns whether it's right.
    private func sharpen(_ id: CGDirectDisplayID) -> Bool {
        func isRight(_ mode: CGDisplayMode) -> Bool {
            (mode.width, mode.height, mode.pixelWidth) == (size.width, size.height, size.width * 2)
        }
        if let mode = CGDisplayCopyDisplayMode(id), isRight(mode) { return true }
        let all = CGDisplayCopyAllDisplayModes(id, [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary) as? [CGDisplayMode] ?? []
        if let mode = all.first(where: isRight) { Self.configure { CGConfigureDisplayWithDisplayMode($0, id, mode, nil) } }
        return false
    }

    private static func configure(_ change: (CGDisplayConfigRef) -> CGError) {
        var configuration: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&configuration) == .success, let configuration else { return }
        if change(configuration) == .success { CGCompleteDisplayConfiguration(configuration, .forSession) }
        else { CGCancelDisplayConfiguration(configuration) }
    }

    /// How long nobody has used the Mac itself. Someone working on it with the phone as a display doesn't touch the phone.
    static var macIdleFor: TimeInterval {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
    }
}
