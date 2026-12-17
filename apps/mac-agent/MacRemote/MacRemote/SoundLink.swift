import AVFoundation
@preconcurrency import ScreenCaptureKit
import WebRTC

/// Sends what the Mac is playing to the phone, over a channel the phone opens while its Mac Sound switch is on.
///
/// Each message is a 4-byte packet number (big-endian) and 5 ms of 48 kHz stereo, 16 bits a sample, little-endian.
/// With the Fast picture it's mono, half the size.
/// That's small enough for one network packet, so a lost one costs 5 ms of sound and never holds up the rest.
final class SoundLink: NSObject, RTCDataChannelDelegate, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    static let frames = 240
    private static let bufferLimit: UInt64 = 64 * 1024

    private let queue = DispatchQueue(label: "MacRemote.sound", qos: .userInteractive)
    private let channel: RTCDataChannel
    private let testMode: Bool
    private var stream: SCStream?
    private var timer: DispatchSourceTimer?
    private var pending: [Int16] = []
    private var number: UInt32 = 0
    private var stopped = false
    private var mono = false
    /// Why sound couldn't start, for the owner's window.
    var onProblem: ((String) -> Void)?

    init(channel: RTCDataChannel, testMode: Bool) {
        self.channel = channel
        self.testMode = testMode
        super.init()
        channel.delegate = self
        if channel.readyState == .open { start() }
    }

    func dataChannelDidChangeState(_ channel: RTCDataChannel) {
        if channel.readyState == .open { start() } else if channel.readyState != .connecting { stop() }
    }

    func dataChannel(_ channel: RTCDataChannel, didReceiveMessageWith buffer: RTCDataBuffer) {}

    private func start() {
        queue.async { [self] in
            guard stream == nil, timer == nil, !stopped else { return }
            if testMode { return hum() }
            Task {
                do { try await capture() } catch { onProblem?("Couldn't send this Mac's sound: \(error.localizedDescription)") }
            }
        }
    }

    func stop() {
        queue.async { [self] in
            stopped = true
            timer?.cancel()
            timer = nil
            let stream = stream
            self.stream = nil
            Task { try? await stream?.stopCapture() }
        }
    }

    func setMono(_ mono: Bool) { queue.async { self.mono = mono } }

    /// macOS ends a capture when displays change; pick the sound up again.
    func stream(_ stream: SCStream, didStopWithError error: any Error) {
        queue.async { self.stream = nil }
        queue.asyncAfter(deadline: .now() + 2) { self.start() }
    }

    private func capture() async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        guard let display = content.displays.first else { throw CapabilityProbeError.noDisplay }
        let configuration = SCStreamConfiguration()
        configuration.capturesAudio = true
        configuration.sampleRate = 48_000
        configuration.channelCount = 2
        configuration.excludesCurrentProcessAudio = true
        // Only the sound is wanted; the picture has its own stream.
        configuration.width = 16
        configuration.height = 16
        configuration.minimumFrameInterval = CMTime(value: 10, timescale: 1)
        let stream = SCStream(filter: SCContentFilter(display: display, excludingWindows: []), configuration: configuration, delegate: self)
        try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue)
        try await stream.startCapture()
        queue.async { [self] in
            if stopped { Task { try? await stream.stopCapture() } } else { self.stream = stream }
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, sampleBuffer.isValid else { return }
        try? sampleBuffer.withAudioBufferList { list, _ in
            // Separate channels of 32-bit floats; one channel when the Mac plays mono.
            guard let left = list.first?.mData, let bytes = list.first?.mDataByteSize else { return }
            let count = Int(bytes) / 4
            let l = left.assumingMemoryBound(to: Float.self)
            let r = list.count > 1 ? list[1].mData?.assumingMemoryBound(to: Float.self) ?? l : l
            pending.reserveCapacity(pending.count + count * 2)
            for index in 0..<count {
                pending.append(Self.sample(l[index]))
                pending.append(Self.sample(r[index]))
            }
        }
        flush()
    }

    private static func sample(_ value: Float) -> Int16 { Int16(max(-1, min(1, value.isFinite ? value : 0)) * 32_767) }

    private func flush() {
        let size = Self.frames * 2
        var start = 0
        while pending.count - start >= size {
            let part = pending[start..<(start + size)]
            start += size
            defer { number &+= 1 }
            // Silence isn't sent; the numbers still count on, so the phone knows how long it lasted.
            guard channel.bufferedAmount < Self.bufferLimit, part.contains(where: { $0 != 0 }) else { continue }
            var head = number.bigEndian
            var message = Data(bytes: &head, count: 4)
            let samples = mono ? stride(from: part.startIndex, to: part.endIndex, by: 2).map { Int16((Int(part[$0]) + Int(part[$0 + 1])) / 2) } : Array(part)
            samples.withUnsafeBytes { message.append(contentsOf: $0) }
            channel.sendData(RTCDataBuffer(data: message, isBinary: true))
        }
        pending.removeFirst(start)
    }

    /// Test mode: a steady 440 Hz note instead of the Mac's real sound.
    private func hum() {
        print("sound on")
        var at = 0
        let timer = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
        timer.schedule(deadline: .now(), repeating: 0.02)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            for _ in 0..<960 {
                let value = Self.sample(Float(sin(Double(at) * 2 * .pi * 440 / 48_000) * 0.3))
                self.pending += [value, value]
                at += 1
            }
            self.flush()
        }
        timer.resume()
        self.timer = timer
    }
}
