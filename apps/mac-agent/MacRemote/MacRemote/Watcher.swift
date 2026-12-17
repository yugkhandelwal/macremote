import AppKit
import IOKit.pwr_mgt
import ScreenCaptureKit

/// Tell Me When: watches part of the screen for a phone, which may disconnect meanwhile.
@MainActor
final class Watcher {
    struct Watch {
        let phoneId: String
        let phoneName: String
        let goal: WatchJudge.Goal
        let started = Date()
    }

    enum Outcome { case happened, closed, tooLong }

    private(set) var current: Watch?
    private var task: Task<Void, Never>?
    private static let interval = 2.0
    private static let limit: TimeInterval = 12 * 3600

    /// `grab` returns a small grey picture, nil when there's nothing to compare now (the screen is locked or asleep),
    /// or throws when what it watches is gone.
    func start(_ watch: Watch, grab: @escaping @MainActor () async throws -> [UInt8]?, done: @escaping @MainActor (Outcome) -> Void) {
        stop()
        current = watch
        task = Task { [weak self] in
            // The display must stay on, or there'd be nothing to see.
            var assertion: IOPMAssertionID = 0
            IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                        "MacRemote: watching the screen for a phone" as CFString, &assertion)
            defer { IOPMAssertionRelease(assertion) }
            var judge = WatchJudge(goal: watch.goal)
            var outcome = Outcome.tooLong
            while Date().timeIntervalSince(watch.started) < Self.limit {
                do {
                    if let picture = try await grab(), judge.add(picture) { outcome = .happened; break }
                } catch {
                    outcome = .closed
                    break
                }
                try? await Task.sleep(for: .seconds(Self.interval))
                if Task.isCancelled { return }
            }
            guard let self, !Task.isCancelled else { return }
            self.current = nil
            self.task = nil
            done(outcome)
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        current = nil
    }

    /// A small grey picture of `area` (0–1 of what the phone was shown).
    static func grab(_ target: CaptureTarget, area: CGRect) async throws -> [UInt8]? {
        guard !ScreenLock.isLocked else { return nil }
        let frame: CGRect
        let filter: SCContentFilter
        // Failing to list windows can be a passing fault; a missing window is final.
        guard let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false) else { return nil }
        switch target {
        case let .display(id):
            guard CGDisplayIsAsleep(id) == 0, let display = content.displays.first(where: { $0.displayID == id }) else { return nil }
            frame = CGDisplayBounds(id)
            filter = SCContentFilter(display: display, excludingWindows: PrivateWindows.among(content.windows))
        case let .window(id):
            guard let window = content.windows.first(where: { $0.windowID == id }) else { throw RemoteController.Failure("That window has closed") }
            frame = window.frame
            filter = SCContentFilter(desktopIndependentWindow: window)
        }
        let configuration = SCStreamConfiguration()
        configuration.sourceRect = CGRect(x: area.minX * frame.width, y: area.minY * frame.height, width: area.width * frame.width, height: area.height * frame.height)
        let scale = min(1, 240 / max(configuration.sourceRect.width, configuration.sourceRect.height))
        configuration.width = max(8, Int(configuration.sourceRect.width * scale))
        configuration.height = max(8, Int(configuration.sourceRect.height * scale))
        configuration.showsCursor = false
        guard let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration) else { return nil }
        return grey(image)
    }

    static func grey(_ image: CGImage) -> [UInt8]? {
        var pixels = [UInt8](repeating: 0, count: image.width * image.height)
        let drawn = pixels.withUnsafeMutableBytes { buffer in
            CGContext(data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width,
                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
                .map { $0.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height)) } != nil
        }
        return drawn ? pixels : nil
    }
}
