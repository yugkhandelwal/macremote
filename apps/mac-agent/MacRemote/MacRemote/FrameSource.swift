import CoreMedia
import CoreVideo
import ScreenCaptureKit

protocol FrameSource: AnyObject {
    var onFrame: ((CVPixelBuffer) -> Void)? { get set }
    var onStop: ((Error?) -> Void)? { get set }
    func start() async throws
    func stop() async
}

enum CaptureSize {
    /// The negotiated H.264 level 3.1 caps a frame at 3,600 macroblocks (16 × 16 pixels).
    /// WebRTC refuses to encode anything larger.
    static func fit(width: Int, height: Int) -> (width: Int, height: Int) {
        let scale = min(1, (Double(3600 * 256) / Double(width * height)).squareRoot())
        func align(_ value: Int) -> Int { max(16, Int(Double(value) * scale) / 16 * 16) }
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

    func start() async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() })
            ?? content.displays.first else { throw CapabilityProbeError.noDisplay }
        let size = CaptureSize.fit(width: display.width, height: display.height)
        let configuration = SCStreamConfiguration()
        configuration.width = size.width
        configuration.height = size.height
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 30)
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

/// Moving bars for testing the video path without capturing the screen.
final class SyntheticSource: FrameSource {
    var onFrame: ((CVPixelBuffer) -> Void)?
    var onStop: ((Error?) -> Void)?
    private let queue = DispatchQueue(label: "MacRemote.synthetic", qos: .userInteractive)
    private var timer: DispatchSourceTimer?
    private var frame = 0

    func start() async throws {
        let timer = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
        timer.schedule(deadline: .now(), repeating: 1.0 / 30.0)
        timer.setEventHandler { [weak self] in self?.tick() }
        timer.resume()
        self.timer = timer
    }

    func stop() async {
        timer?.cancel()
        timer = nil
    }

    private func tick() {
        let size = CaptureSize.fit(width: 1512, height: 982)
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
                let shade = 40 + ((y + frame * 4) / 32 % 6) * 30
                memset(luma + y * stride, Int32(shade), stride)
            }
            memset(chroma, 128, CVPixelBufferGetBytesPerRowOfPlane(buffer, 1) * CVPixelBufferGetHeightOfPlane(buffer, 1))
        }
        CVPixelBufferUnlockBaseAddress(buffer, [])
        frame += 1
        onFrame?(buffer)
    }
}
