import CoreMedia
import CoreVideo
import ImageIO
import ScreenCaptureKit
import VideoToolbox

protocol FrameSource: AnyObject {
    var onFrame: ((CVPixelBuffer) -> Void)? { get set }
    var onStop: ((Error?) -> Void)? { get set }
    func start() async throws
    func stop() async
    func setDetail(_ detail: PictureDetail) async
    /// Whether the picture includes the pointer. Off while the phone draws its own.
    func setShowsCursor(_ shows: Bool) async
    /// Takes MacRemote's own private windows out of the picture again after one has opened. Throws if it can't.
    func refresh() async throws
    /// What's being shown.
    var target: CaptureTarget { get }
    /// Switches what's shown, without restarting the stream. Returns a name for it.
    func select(_ target: CaptureTarget) async throws -> String
    /// Called when a shown window closes; capture has already gone back to the main display.
    var onTargetChange: ((CaptureTarget, String) -> Void)? { get set }
}

/// Frames per second for capture and encoding. Halves the wait for the next frame compared with 30.
let streamFrameRate = Int(ProcessInfo.processInfo.environment["MACREMOTE_TEST_FPS"] ?? "") ?? 60

/// How many of the shown display's pixels are sent.
enum PictureDetail: String {
    /// Half as many each way.
    case fast
    /// As many as the Mac encodes within a 60th of a second, which is more than a phone has. The usual one.
    case sharp
    /// All of them, for a picture that's zoomed in or on a large screen.
    case full
}

enum CaptureSize {
    /// About 2270 × 1475. An M4 encodes this in 8 ms; a whole Retina display takes 18, longer than a frame lasts.
    static let sharpMacroblocks = 13_100

    static func fit(width: Int, height: Int, detail: PictureDetail) -> (width: Int, height: Int) {
        switch detail {
        case .fast: fit(width: width / 2, height: height / 2)
        case .sharp: fit(width: width, height: height, macroblocks: sharpMacroblocks)
        case .full: fit(width: width, height: height)
        }
    }

    /// H.264 level 5.2 (see `SharpEncoderFactory`) allows 36,864 macroblocks (16 × 16 pixels) a frame,
    /// enough for a Retina display's full pixels at 30 fps.
    static let maxMacroblocks = 36_864

    static func fit(width: Int, height: Int, macroblocks: Int = maxMacroblocks) -> (width: Int, height: Int) {
        let scale = min(1, (Double(macroblocks * 256) / Double(width * height)).squareRoot())
        func align(_ value: Int) -> Int { max(16, Int(Double(value) * scale) / 2 * 2) }
        return (align(width), align(height))
    }
}

final class ScreenSource: NSObject, FrameSource, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    var onFrame: ((CVPixelBuffer) -> Void)?
    var onStop: ((Error?) -> Void)?
    var onTargetChange: ((CaptureTarget, String) -> Void)?
    private let queue = DispatchQueue(label: "MacRemote.capture", qos: .userInteractive)
    private let frame: TargetFrame
    private var stream: SCStream?
    private var timer: DispatchSourceTimer?
    private var latest: CVPixelBuffer?
    private var latestSent = DispatchTime.now()
    private var ticks = 0
    private var configuration: SCStreamConfiguration?
    private var pixels = (width: 0, height: 0)
    private var detail = PictureDetail.sharp
    private var showsCursor = true
    private(set) var target: CaptureTarget
    private var switching = false

    init(target: CaptureTarget, frame: TargetFrame) {
        self.target = target
        self.frame = frame
    }

    func start() async throws {
        let (filter, name) = try await makeFilter(for: target)
        _ = name
        let configuration = SCStreamConfiguration()
        let size = captureSize()
        configuration.width = size.width
        configuration.height = size.height
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(streamFrameRate))
        configuration.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        configuration.showsCursor = showsCursor
        configuration.queueDepth = 5
        let stream = SCStream(filter: filter, configuration: configuration, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        try await stream.startCapture()
        self.stream = stream
        self.configuration = configuration

        // ScreenCaptureKit sends nothing while the screen is still, so repeat the last frame
        // to let a new viewer, or one that lost packets, get a picture. Once a second, follow a shown window.
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 0.2, repeating: 0.2)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            self.ticks += 1
            if self.ticks % 5 == 0 { self.followWindow(); self.followDisplay() }
            guard let latest = self.latest,
                  DispatchTime.now().uptimeNanoseconds - self.latestSent.uptimeNanoseconds > 180_000_000 else { return }
            self.send(latest)
        }
        timer.resume()
        self.timer = timer
    }

    func stop() async {
        timer?.cancel()
        timer = nil
        try? await stream?.stopCapture()
        stream = nil
        queue.sync { latest = nil }
    }

    func select(_ target: CaptureTarget) async throws -> String {
        switching = true
        defer { switching = false }
        let (filter, name) = try await makeFilter(for: target)
        guard let stream, let configuration else { throw CapabilityProbeError.noDisplay }
        if case .window = target { self.target = target }
        let size = captureSize()
        configuration.width = size.width
        configuration.height = size.height
        try await stream.updateContentFilter(filter)
        try await stream.updateConfiguration(configuration)
        if case let .window(id) = target { CaptureSources.raise(id) }
        return name
    }

    /// Builds the filter for a target and records its on-screen frame and pixel size.
    private func makeFilter(for target: CaptureTarget) async throws -> (SCContentFilter, String) {
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        switch target {
        case let .display(id):
            guard let display = content.displays.first(where: { $0.displayID == id })
                ?? content.displays.first(where: { $0.displayID == CGMainDisplayID() }) ?? content.displays.first else {
                throw CapabilityProbeError.noDisplay
            }
            // Capture real pixels, not points, so text is as sharp on the phone as on the Mac.
            let mode = CGDisplayCopyDisplayMode(display.displayID)
            pixels = (mode?.pixelWidth ?? display.width, mode?.pixelHeight ?? display.height)
            frame.current = CGDisplayBounds(display.displayID)
            // The display asked for may be gone; remember the one really shown, so it can be followed.
            self.target = .display(display.displayID)
            return (SCContentFilter(display: display, excludingWindows: PrivateWindows.among(content.windows)), CaptureSources.displayName(display.displayID))
        case let .window(id):
            guard let window = content.windows.first(where: { $0.windowID == id }) else {
                throw RemoteController.Failure("That window has closed")
            }
            let rect = CaptureSources.windowFrame(id) ?? window.frame
            setWindowPixels(rect)
            frame.current = rect
            let app = window.owningApplication?.applicationName ?? "Window"
            let title = window.title.flatMap { $0.isEmpty ? nil : $0 }
            return (SCContentFilter(desktopIndependentWindow: window), title.map { "\(app) — \($0)" } ?? app)
        }
    }

    func refresh() async throws {
        guard case .display = target, let stream else { return }
        // A window that has just opened takes a moment to be listed.
        for _ in 0..<20 {
            let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
            if PrivateWindows.among(content.windows).count >= PrivateWindows.count {
                return try await stream.updateContentFilter(makeFilter(for: target).0)
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw RemoteController.Failure("macOS didn't let MacRemote keep the curtain out of the picture.")
    }

    private func setWindowPixels(_ rect: CGRect) {
        let scale = CaptureSources.scale(for: rect)
        pixels = (Int(rect.width * scale), Int(rect.height * scale))
    }

    /// Keeps input mapped to a shown window as it moves or resizes, and goes back to the display if it closes.
    private func followWindow() {
        guard case let .window(id) = target, !switching else { return }
        guard let rect = CaptureSources.windowFrame(id) else {
            Task {
                let target = CaptureTarget.mainDisplay
                if let name = try? await self.select(target) { self.onTargetChange?(target, name) }
            }
            return
        }
        let old = frame.current
        frame.current = rect
        guard rect.size != old.size, let stream, let configuration else { return }
        setWindowPixels(rect)
        let size = captureSize()
        configuration.width = size.width
        configuration.height = size.height
        Task { try? await stream.updateConfiguration(configuration) }
    }

    /// Keeps the picture and taps right when the shown display changes resolution or arrangement, and moves to
    /// the main display if the shown one is unplugged.
    private func followDisplay() {
        guard case let .display(id) = target, !switching else { return }
        guard CGDisplayIsOnline(id) != 0 else {
            Task {
                let target = CaptureTarget.mainDisplay
                if let name = try? await self.select(target) { self.onTargetChange?(target, name) }
            }
            return
        }
        guard let mode = CGDisplayCopyDisplayMode(id) else { return }
        let bounds = CGDisplayBounds(id)
        if bounds != frame.current { frame.current = bounds }
        guard (mode.pixelWidth, mode.pixelHeight) != (pixels.width, pixels.height), let stream, let configuration else { return }
        pixels = (mode.pixelWidth, mode.pixelHeight)
        let size = captureSize()
        configuration.width = size.width
        configuration.height = size.height
        Task { try? await stream.updateConfiguration(configuration) }
    }

    private func send(_ buffer: CVPixelBuffer) {
        latestSent = .now()
        onFrame?(buffer)
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]],
              let raw = attachments.first?[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete,
              let buffer = sampleBuffer.imageBuffer else { return }
        latest = buffer
        send(buffer)
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        onStop?(error)
    }
}

extension ScreenSource {
    private func captureSize() -> (width: Int, height: Int) {
        CaptureSize.fit(width: pixels.width, height: pixels.height, detail: detail)
    }

    func setDetail(_ detail: PictureDetail) async {
        guard detail != self.detail else { return }
        self.detail = detail
        guard let stream, let configuration else { return }
        let size = captureSize()
        configuration.width = size.width
        configuration.height = size.height
        try? await stream.updateConfiguration(configuration)
    }
}

extension ScreenSource {
    func setShowsCursor(_ shows: Bool) async {
        showsCursor = shows
        guard let stream, let configuration, configuration.showsCursor != shows else { return }
        configuration.showsCursor = shows
        try? await stream.updateConfiguration(configuration)
    }
}

/// Moving bars for testing the video path without capturing the screen.
final class SyntheticSource: FrameSource, @unchecked Sendable {
    var onFrame: ((CVPixelBuffer) -> Void)?
    var onStop: ((Error?) -> Void)?
    var onTargetChange: ((CaptureTarget, String) -> Void)?
    /// Test mode records the choice but keeps drawing bars.
    private(set) var target = CaptureTarget.mainDisplay

    func select(_ target: CaptureTarget) async throws -> String {
        self.target = target
        print("source \(target.id)")
        return target == .mainDisplay ? Self.displayName : Self.windowNames[target.id] ?? "Window \(target.id)"
    }
    /// Names test mode shows for its pretend display and windows.
    static let displayName = "Built-in Display"
    static let windowNames = ["w:4242": "Launch plan.txt", "w:4243": "MacRemote Demo"]
    private let queue = DispatchQueue(label: "MacRemote.synthetic", qos: .userInteractive)
    private var timer: DispatchSourceTimer?
    private var frame = 0
    private let markerLock = NSLock()
    private var marker = false

    /// Flips a square in the top-left corner, so a test can time input until the change shows on the phone.
    func toggleMarker() { markerLock.withLock { marker.toggle() } }

    // Test settings for latency experiments.
    private static let environment = ProcessInfo.processInfo.environment
    private let fps = Double(streamFrameRate)
    /// Like the real screen: no new frames while nothing changes, apart from a repeat every 200 ms.
    private let still = environment["MACREMOTE_TEST_STILL"] == "1"
    private var size = CaptureSize.fit(width: 3024, height: 1964, detail: .sharp)
    private var lastMarker = false
    private var lastSent = DispatchTime.now()
    /// MACREMOTE_TEST_IMAGE: send this picture instead of bars, for demos and screenshots.
    private static let demoImage: CGImage? = environment["MACREMOTE_TEST_IMAGE"].flatMap { path in
        CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
    }
    private var demoCache: (width: Int, height: Int, buffer: CVPixelBuffer)?

    /// The demo picture as an NV12 frame at the current size, made once per size.
    private func demoFrame() -> CVPixelBuffer? {
        guard let image = Self.demoImage else { return nil }
        if let cache = demoCache, cache.width == size.width, cache.height == size.height { return cache.buffer }
        var bgra: CVPixelBuffer?, nv12: CVPixelBuffer?
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary
        CVPixelBufferCreate(kCFAllocatorDefault, size.width, size.height, kCVPixelFormatType_32BGRA, attributes, &bgra)
        CVPixelBufferCreate(kCFAllocatorDefault, size.width, size.height, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, attributes, &nv12)
        guard let bgra, let nv12 else { return nil }
        CVPixelBufferLockBaseAddress(bgra, [])
        if let context = CGContext(data: CVPixelBufferGetBaseAddress(bgra), width: size.width, height: size.height, bitsPerComponent: 8,
                                   bytesPerRow: CVPixelBufferGetBytesPerRow(bgra), space: CGColorSpaceCreateDeviceRGB(),
                                   bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) {
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: size.width, height: size.height))
        }
        CVPixelBufferUnlockBaseAddress(bgra, [])
        var session: VTPixelTransferSession?
        VTPixelTransferSessionCreate(allocator: kCFAllocatorDefault, pixelTransferSessionOut: &session)
        guard let session, VTPixelTransferSessionTransferImage(session, from: bgra, to: nv12) == noErr else { return nil }
        demoCache = (size.width, size.height, nv12)
        return nv12
    }

    func start() async throws {
        let timer = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
        timer.schedule(deadline: .now(), repeating: 1.0 / fps)
        timer.setEventHandler { [weak self] in self?.tick() }
        timer.resume()
        self.timer = timer
    }

    func stop() async {
        timer?.cancel()
        timer = nil
    }

    func refresh() async throws {}

    func setShowsCursor(_ shows: Bool) async { print("pointer in picture: \(shows)") }

    func setDetail(_ detail: PictureDetail) async {
        print("quality \(detail)")
        queue.async { self.size = CaptureSize.fit(width: 3024, height: 1964, detail: detail) }
    }

    private func tick() {
        let markerNow = markerLock.withLock { marker }
        if still {
            guard markerNow != lastMarker || DispatchTime.now().uptimeNanoseconds - lastSent.uptimeNanoseconds > 200_000_000 else { return }
        }
        lastMarker = markerNow
        lastSent = DispatchTime.now()
        if let demo = demoFrame() {
            frame += 1
            onFrame?(demo)
            return
        }
        var created: CVPixelBuffer?
        CVPixelBufferCreate(
            kCFAllocatorDefault, size.width, size.height, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &created
        )
        guard let buffer = created else { return }
        CVPixelBufferLockBaseAddress(buffer, [])
        if let luma = CVPixelBufferGetBaseAddressOfPlane(buffer, 0),
           let chroma = CVPixelBufferGetBaseAddressOfPlane(buffer, 1) {
            let stride = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
            for y in 0..<size.height {
                let shade = 40 + ((y + (still ? 0 : frame * 4)) / 32 % 6) * 30
                memset(luma + y * stride, Int32(shade), stride)
            }
            let markerShade: Int32 = markerNow ? 235 : 16
            for y in 0..<256 { memset(luma + y * stride, markerShade, 256) }
            memset(chroma, 128, CVPixelBufferGetBytesPerRowOfPlane(buffer, 1) * CVPixelBufferGetHeightOfPlane(buffer, 1))
        }
        CVPixelBufferUnlockBaseAddress(buffer, [])
        frame += 1
        onFrame?(buffer)
    }
}
