import AVFoundation
@preconcurrency import ScreenCaptureKit
import WebRTC

/// What the Mac is playing: 48 kHz stereo, 16 bits a sample, left and right in turn. Never the microphone.
final class SoundCapture: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    /// One for all captures, so the last of one phone's sound never mixes with the first of the next one's.
    static let queue = DispatchQueue(label: "MacRemote.sound", qos: .userInteractive)
    private var queue: DispatchQueue { Self.queue }
    private let testMode: Bool
    private var stream: SCStream?
    private var timer: DispatchSourceTimer?
    private var wanted = false
    private var starting = false
    /// Called on `queue` with each new piece of sound.
    var onSamples: (([Int16]) -> Void)?
    /// Why sound couldn't start, for the owner's window.
    var onProblem: ((String) -> Void)?

    init(testMode: Bool) { self.testMode = testMode }

    func start() {
        queue.async { [self] in
            wanted = true
            begin()
        }
    }

    func stop() {
        queue.async { [self] in
            wanted = false
            timer?.cancel()
            timer = nil
            let stream = stream
            self.stream = nil
            Task { try? await stream?.stopCapture() }
        }
    }

    private func begin() {
        guard wanted, !starting, stream == nil, timer == nil else { return }
        if testMode { return hum() }
        starting = true
        Task {
            let started: SCStream?
            do { started = try await capture() } catch {
                started = nil
                onProblem?("Couldn't send this Mac's sound: \(error.localizedDescription)")
            }
            queue.async { [self] in
                starting = false
                if wanted { stream = started } else { Task { try? await started?.stopCapture() } }
            }
        }
    }

    /// macOS ends a capture when displays change; pick the sound up again.
    func stream(_ stream: SCStream, didStopWithError error: any Error) {
        queue.async { self.stream = nil }
        queue.asyncAfter(deadline: .now() + 2) { self.begin() }
    }

    private func capture() async throws -> SCStream {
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
        return stream
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, sampleBuffer.isValid else { return }
        var samples: [Int16] = []
        try? sampleBuffer.withAudioBufferList { list, _ in
            // Separate channels of 32-bit floats; one channel when the Mac plays mono.
            guard let left = list.first?.mData, let bytes = list.first?.mDataByteSize else { return }
            let count = Int(bytes) / 4
            let l = left.assumingMemoryBound(to: Float.self)
            let r = list.count > 1 ? list[1].mData?.assumingMemoryBound(to: Float.self) ?? l : l
            samples.reserveCapacity(count * 2)
            for index in 0..<count {
                samples.append(Self.sample(l[index]))
                samples.append(Self.sample(r[index]))
            }
        }
        if !samples.isEmpty { onSamples?(samples) }
    }

    private static func sample(_ value: Float) -> Int16 { Int16(max(-1, min(1, value.isFinite ? value : 0)) * 32_767) }

    /// Test mode: steady notes instead of the Mac's real sound, 440 Hz on the left and 660 Hz on the right.
    private func hum() {
        print("sound on")
        let loudness = ProcessInfo.processInfo.environment["MACREMOTE_TONE"].flatMap(Double.init) ?? 0.3
        var at = 0
        let timer = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
        timer.schedule(deadline: .now(), repeating: 0.02)
        timer.setEventHandler { [weak self] in
            var samples: [Int16] = []
            for _ in 0..<960 {
                for pitch in [440.0, 660] { samples.append(Self.sample(Float(sin(Double(at) * 2 * .pi * pitch / 48_000) * loudness))) }
                at += 1
            }
            self?.onSamples?(samples)
        }
        timer.resume()
        self.timer = timer
    }
}

/// The Mac's sound as WebRTC's microphone, so it's sent like the sound of a call: compressed, ahead of the picture,
/// and smoothed over by the phone when packets are late or lost. There is no real microphone or speaker behind it.
final class SoundInput: NSObject, RTCAudioDevice, @unchecked Sendable {
    private static let frames = 480                 // 10 ms, the pieces WebRTC works in
    private let lock = NSLock()
    private var delegate: RTCAudioDeviceDelegate?
    private var recording = false
    private var pending: [Int16] = []
    private var time = 0.0

    /// Sound to send; dropped unless a phone is listening. Always called on the same queue.
    func add(_ samples: [Int16]) {
        let (delegate, recording) = lock.withLock { (self.delegate, self.recording) }
        guard let delegate, recording else { return pending.removeAll() }
        pending += samples
        let size = Self.frames * 2
        var start = 0
        while pending.count - start >= size {
            pending.withUnsafeMutableBufferPointer { buffer in
                var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(
                    mNumberChannels: 2, mDataByteSize: UInt32(size * 2), mData: buffer.baseAddress! + start
                ))
                var flags = AudioUnitRenderActionFlags()
                var stamp = AudioTimeStamp()
                stamp.mFlags = [.sampleTimeValid, .hostTimeValid]
                stamp.mSampleTime = time
                stamp.mHostTime = mach_absolute_time()
                // The count is of samples, left and right together: WebRTC reads exactly that many from the buffer.
                _ = delegate.deliverRecordedData(&flags, &stamp, 1, UInt32(size), &list, nil, nil)
            }
            time += Double(Self.frames)
            start += size
        }
        pending.removeFirst(start)
    }

    let deviceInputSampleRate = 48_000.0
    let inputIOBufferDuration = 0.01
    let inputNumberOfChannels = 2
    let inputLatency = 0.0
    let deviceOutputSampleRate = 48_000.0
    let outputIOBufferDuration = 0.01
    let outputNumberOfChannels = 2
    let outputLatency = 0.0

    var isInitialized: Bool { lock.withLock { delegate != nil } }
    func initialize(with delegate: RTCAudioDeviceDelegate) -> Bool {
        lock.withLock { self.delegate = delegate }
        return true
    }
    func terminateDevice() -> Bool {
        lock.withLock { delegate = nil; recording = false }
        return true
    }

    // Nothing is ever played on the Mac.
    private(set) var isPlayoutInitialized = false
    private(set) var isPlaying = false
    func initializePlayout() -> Bool { isPlayoutInitialized = true; return true }
    func startPlayout() -> Bool { isPlaying = true; return true }
    func stopPlayout() -> Bool { isPlaying = false; isPlayoutInitialized = false; return true }

    private(set) var isRecordingInitialized = false
    var isRecording: Bool { lock.withLock { recording } }
    func initializeRecording() -> Bool { isRecordingInitialized = true; return true }
    func startRecording() -> Bool { lock.withLock { recording = true }; return true }
    func stopRecording() -> Bool { lock.withLock { recording = false }; isRecordingInitialized = false; return true }
}

/// The sound track of one phone's connection. It's in the connection from the start and carries nothing until the
/// phone turns Mac Sound on.
final class SoundTrack {
    private let capture: SoundCapture
    private let sender: RTCRtpSender
    private let track: RTCAudioTrack

    init?(peer: RTCPeerConnection, factory: RTCPeerConnectionFactory, input: SoundInput, testMode: Bool, onProblem: @escaping (String) -> Void) {
        let options = RTCRtpTransceiverInit()
        options.direction = .sendOnly
        // A stream of its own: tied to the picture's, the phone would hold the picture back to match the sound.
        options.streamIds = ["macremote-sound"]
        // Music, not a voice in a noisy room: leave it as it is.
        let plain = Dictionary(uniqueKeysWithValues: ["googEchoCancellation", "googAutoGainControl", "googNoiseSuppression", "googHighpassFilter"].map { ($0, "false") })
        let source = factory.audioSource(with: RTCMediaConstraints(mandatoryConstraints: plain, optionalConstraints: nil))
        guard let transceiver = peer.addTransceiver(of: .audio, init: options) else { return nil }
        track = factory.audioTrack(with: source, trackId: "sound")
        sender = transceiver.sender
        capture = SoundCapture(testMode: testMode)
        capture.onSamples = { input.add($0) }
        capture.onProblem = onProblem
    }

    func set(on: Bool) {
        sender.track = on ? track : nil
        if on {
            let parameters = sender.parameters
            for encoding in parameters.encodings {
                encoding.maxBitrateBps = 96_000
                encoding.networkPriority = .high
                encoding.bitratePriority = 4
            }
            sender.parameters = parameters
            capture.start()
        } else {
            capture.stop()
        }
    }

    func stop() { capture.stop() }
}

/// The sound for a phone page from before 0.9.1, uncompressed over a channel the page opens.
///
/// Each message is a 4-byte packet number (big-endian) and 5 ms of 48 kHz stereo, 16 bits a sample, little-endian.
/// With the Fast picture it's mono, half the size.
/// That's small enough for one network packet, so a lost one costs 5 ms of sound and never holds up the rest.
final class SoundLink: NSObject, RTCDataChannelDelegate, @unchecked Sendable {
    static let frames = 240
    private static let bufferLimit: UInt64 = 64 * 1024

    private let channel: RTCDataChannel
    private let capture: SoundCapture
    private var pending: [Int16] = []
    private var number: UInt32 = 0
    private var mono = false

    init(channel: RTCDataChannel, testMode: Bool, onProblem: @escaping (String) -> Void) {
        self.channel = channel
        capture = SoundCapture(testMode: testMode)
        super.init()
        capture.onProblem = onProblem
        capture.onSamples = { [weak self] in self?.send($0) }
        channel.delegate = self
        if channel.readyState == .open { capture.start() }
    }

    func dataChannelDidChangeState(_ channel: RTCDataChannel) {
        if channel.readyState == .open { capture.start() } else if channel.readyState != .connecting { stop() }
    }

    func dataChannel(_ channel: RTCDataChannel, didReceiveMessageWith buffer: RTCDataBuffer) {}

    func stop() { capture.stop() }

    func setMono(_ mono: Bool) { SoundCapture.queue.async { self.mono = mono } }

    private func send(_ samples: [Int16]) {
        pending += samples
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
}
