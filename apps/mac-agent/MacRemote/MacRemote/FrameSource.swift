import CoreMedia
import CoreVideo
import ScreenCaptureKit

protocol FrameSource: AnyObject {
    var onFrame: ((CVPixelBuffer) -> Void)? { get set }
    var onStop: ((Error?) -> Void)? { get set }
    func start() async throws
    func stop() async
    /// Sharp sends the display's real pixels; otherwise half as many each way, which encodes about 20 ms faster.
    func setSharp(_ sharp: Bool) async
}

/// Frames per second for capture and encoding. Halves the wait for the next frame compared with 30.
let streamFrameRate = Int(ProcessInfo.processInfo.environment["MACREMOTE_TEST_FPS"] ?? "") ?? 60

enum CaptureSize {
    /// H.264 level 5.2 (see `SharpEncoderFactory`) allows 36,864 macroblocks (16 × 16 pixels) a frame,
    /// enough for a Retina display's full pixels at 30 fps.
    static let maxMacroblocks = 36_864

    static func fit(width: Int, height: Int) -> (width: Int, height: Int) {
        let scale = min(1, (Double(maxMacroblocks * 256) / Double(width * height)).squareRoot())
        func align(_ value: Int) -> Int { max(16, Int(Double(value) * scale) / 2 * 2) }
        return (align(width), align(height))
    }
}

final class ScreenSource: NSObject, FrameSource, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    var onFrame: ((CVPixelBuffer) -> Void)?
    var onStop: ((Error?) -> Void)?
    private let queue = DispatchQueue(label: "MacRemote.capture", qos: .userInteractive)
    private var stream: SCStream?
    private var timer: DispatchSourceTimer?
    private var latest: CVPixelBuffer?
    private var latestSent = DispatchTime.now()
    private var configuration: SCStreamConfiguration?
    private var pixels = (width: 0, height: 0)
    private var sharp = true

    func start() async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() })
            ?? content.displays.first else { throw CapabilityProbeError.noDisplay }
        // Capture real pixels, not points, so text is as sharp on the phone as on the Mac.
        let mode = CGDisplayCopyDisplayMode(display.displayID)
        pixels = (mode?.pixelWidth ?? display.width, mode?.pixelHeight ?? display.height)
        let configuration = SCStreamConfiguration()
        let size = captureSize()
        configuration.width = size.width
        configuration.height = size.height
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(streamFrameRate))
        configuration.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        configuration.showsCursor = true
        configuration.queueDepth = 5
        let stream = SCStream(
            filter: SCContentFilter(display: display, excludingWindows: []),
            configuration: configuration, delegate: self
        )
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        try await stream.startCapture()
        self.stream = stream
        self.configuration = configuration

        // ScreenCaptureKit sends nothing while the screen is still, so repeat the last frame
        // to let a new viewer, or one that lost packets, get a picture.
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 0.2, repeating: 0.2)
        timer.setEventHandler { [weak self] in
            guard let self, let latest = self.latest,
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
        sharp ? CaptureSize.fit(width: pixels.width, height: pixels.height)
            : CaptureSize.fit(width: pixels.width / 2, height: pixels.height / 2)
    }

    func setSharp(_ sharp: Bool) async {
        guard sharp != self.sharp, let stream, let configuration else { return }
        self.sharp = sharp
        let size = captureSize()
        configuration.width = size.width
        configuration.height = size.height
        try? await stream.updateConfiguration(configuration)
    }
}

/// Moving bars for testing the video path without capturing the screen.
final class SyntheticSource: FrameSource, @unchecked Sendable {
    var onFrame: ((CVPixelBuffer) -> Void)?
    var onStop: ((Error?) -> Void)?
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
    private var size = CaptureSize.fit(width: 3024, height: 1964)
    private var lastMarker = false
    private var lastSent = DispatchTime.now()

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

    func setSharp(_ sharp: Bool) async {
        queue.async { self.size = sharp ? CaptureSize.fit(width: 3024, height: 1964) : CaptureSize.fit(width: 1512, height: 982) }
    }

    private func tick() {
        let markerNow = markerLock.withLock { marker }
        if still {
            guard markerNow != lastMarker || DispatchTime.now().uptimeNanoseconds - lastSent.uptimeNanoseconds > 200_000_000 else { return }
        }
        lastMarker = markerNow
        lastSent = DispatchTime.now()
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
