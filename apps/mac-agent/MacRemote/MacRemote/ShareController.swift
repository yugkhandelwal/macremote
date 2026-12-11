import AppKit
import ApplicationServices
import WebRTC

/// Receives the phone's input messages. Exists for one connection.
private final class InputLink: NSObject, RTCDataChannelDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var current: InputController?
    private var mode: Data?

    var input: InputController? { lock.withLock { current } }

    func setMode(control: InputController?) {
        let message = #"{"t":"mode","control":\#(control != nil)}"#
        lock.withLock {
            current = control
            mode = Data(message.utf8)
        }
    }

    func dataChannelDidChangeState(_ channel: RTCDataChannel) {
        switch channel.readyState {
        case .open:
            if let mode = lock.withLock({ mode }) { channel.sendData(RTCDataBuffer(data: mode, isBinary: false)) }
        case .closing, .closed:
            input?.stop()
        default:
            break
        }
    }

    func dataChannel(_ channel: RTCDataChannel, didReceiveMessageWith buffer: RTCDataBuffer) {
        guard !buffer.isBinary else { return }
        input?.handle(buffer.data)
    }
}

/// Shares one video source with one approved viewer at a time over the local network.
@MainActor
final class ShareController {
    struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

        private struct Info: Decodable { let token: String; let urls: [String] }
    private struct OfferID: Decodable { let id: String }
    private struct Answer: Decodable { let sdp: String; let viewerId: String; let address: String }

    enum Access { case denied, view, control }

    var onStatus: (String) -> Void = { _ in }
    var onLink: (String?) -> Void = { _ in }
    var onRunningChange: (Bool) -> Void = { _ in }
    /// Asks the Mac's owner whether the viewer at this address may watch or control.
    var approve: (String) async -> Access = { _ in .denied }

    private var task: Task<Void, Never>?
    private var approvedViewers: [String: Access] = [:]
    private var lastCPU = (time: Date(), seconds: 0.0)
    private let factory = RTCPeerConnectionFactory()
    private let base: URL = {
        let port = ProcessInfo.processInfo.environment["MACREMOTE_LAN_PORT"].flatMap(UInt16.init) ?? 8790
        return URL(string: "http://127.0.0.1:\(port)")!
    }()

    var isRunning: Bool { task != nil }

    /// In test mode no approval is asked and input is only logged, never posted.
    func start(source: FrameSource, testMode: Bool) {
        guard task == nil else { return }
        onRunningChange(true)
        task = Task {
            var message = "Sharing stopped"
            do { try await run(source: source, testMode: testMode) }
            catch is CancellationError {}
            catch let error as URLError where error.code == .cancelled {}
            catch let error as URLError where error.code == .cannotConnectToHost {
                message = "Start the Wi-Fi server first (see README)"
            }
            catch { message = "Sharing stopped: \(error.localizedDescription)" }
            task = nil
            onLink(nil)
            onRunningChange(false)
            onStatus(message)
            print(message)
        }
    }

    func stop() { task?.cancel() }

    private func run(source: FrameSource, testMode: Bool) async throws {
        onStatus("Starting…")
        let info: Info = try decode(await call("GET", "/mac/info"))
        approvedViewers = [:]
        let videoSource = factory.videoSource(forScreenCast: true)
        let capturer = RTCVideoCapturer(delegate: videoSource)
        let track = factory.videoTrack(with: videoSource, trackId: "screen")
        source.onFrame = { buffer in
            videoSource.capturer(capturer, didCapture: RTCVideoFrame(
                buffer: RTCCVPixelBuffer(pixelBuffer: buffer), rotation: ._0,
                timeStampNs: Int64(DispatchTime.now().uptimeNanoseconds)
            ))
        }
        source.onStop = { [weak self] _ in Task { @MainActor in self?.stop() } }

        // Keeps macOS from throttling the app or sleeping while someone may be watching.
        let activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .latencyCritical, .idleDisplaySleepDisabled], reason: "Sharing the screen"
        )
        let heartbeat = Task {
            while !Task.isCancelled {
                _ = try? await call("POST", "/mac/heartbeat")
                try await Task.sleep(for: .seconds(2))
            }
        }
        var failure: Error?
        do {
            try await source.start()
            onLink(info.urls.first.map { "\($0)/#\(info.token)" })
            while true {
                try Task.checkCancellation()
                try await serveViewer(track: track, testMode: testMode)
            }
        } catch { failure = error }
        heartbeat.cancel()
        await source.stop()
        source.onFrame = nil
        ProcessInfo.processInfo.endActivity(activity)
        // A fresh task, because this one may already be cancelled.
        await Task { _ = try? await self.call("DELETE", "/mac/offer") }.value
        if let failure { throw failure }
    }

    private func serveViewer(track: RTCVideoTrack, testMode: Bool) async throws {
        let configuration = RTCConfiguration()
        configuration.sdpSemantics = .unifiedPlan
        let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
        guard let peer = factory.peerConnection(with: configuration, constraints: constraints, delegate: nil),
              let sender = peer.add(track, streamIds: ["macremote"]) else {
            throw Failure("Could not create the video connection")
        }
        let channelConfiguration = RTCDataChannelConfiguration()
        channelConfiguration.isOrdered = true
        guard let channel = peer.dataChannel(forLabel: "input", configuration: channelConfiguration) else {
            throw Failure("Could not create the control channel")
        }
        let link = InputLink()
        channel.delegate = link
        defer {
            link.input?.stop()
            channel.close()
            peer.close()
        }
        let parameters = sender.parameters
        parameters.degradationPreference = NSNumber(value: RTCDegradationPreference.maintainResolution.rawValue)
        for encoding in parameters.encodings {
            encoding.maxBitrateBps = 6_000_000
            encoding.maxFramerate = 30
        }
        sender.parameters = parameters

        try await peer.setLocalDescription(peer.offer(for: constraints))
        for _ in 0..<100 where peer.iceGatheringState != .complete { try await Task.sleep(for: .milliseconds(100)) }
        guard peer.iceGatheringState == .complete, let offer = peer.localDescription else {
            throw Failure("No network connection found")
        }
        let id = try (decode(await call("PUT", "/mac/offer", ["sdp": offer.sdp])) as OfferID).id
        onStatus("Waiting for your phone. Scan the code or open the link.")

        var received: Answer?
        while received == nil {
            try await Task.sleep(for: .milliseconds(400))
            let (status, data) = try await call("GET", "/mac/answer")
            if status == 200 { received = try JSONDecoder().decode(Answer.self, from: data) }
            if status == 410 { return }
        }
        guard let answer = received else { return }

        var access = testMode ? .control : approvedViewers[answer.viewerId] ?? .denied
        if access == .denied {
            onStatus("A phone is asking to use your Mac")
            access = await approve(answer.address)
        }
        try Task.checkCancellation()
        _ = try await call("POST", "/mac/decision", ["id": id, "state": access == .denied ? "denied" : "accepted"])
        guard access != .denied else { return }
        approvedViewers[answer.viewerId] = access
        if access == .control && !testMode && !AXIsProcessTrusted() {
            _ = CapabilityProbe.checkAccessibility()
            approvedViewers[answer.viewerId] = nil
            access = .view
            onStatus("View only: allow MacRemote in Accessibility settings, then reconnect")
        }
        link.setMode(control: access == .control ? InputController(dryRun: testMode) : nil)

        try await peer.setRemoteDescription(RTCSessionDescription(type: .answer, sdp: answer.sdp))
        onStatus("Connecting to your phone…")
        var lostFor = 0.0
        var elapsed = 0
        while true {
            try await Task.sleep(for: .milliseconds(500))
            elapsed += 1
            switch peer.connectionState {
            case .connected: lostFor = 0
            case .failed, .closed: return
            default: lostFor += 0.5
            }
            if lostFor > 5 { return }
            if elapsed % 2 == 0, let reply = try? await call("GET", "/mac/answer"), reply.status == 410 { return }
            if elapsed % 4 == 0, peer.connectionState == .connected { await reportStats(peer) }
        }
    }

    private func reportStats(_ peer: RTCPeerConnection) async {
        let report = await peer.statistics()
        guard let video = report.statistics.values.first(where: { $0.type == "outbound-rtp" })?.values else { return }
        func number(_ key: String) -> Int { (video[key] as? NSNumber)?.intValue ?? 0 }
        let pair = report.statistics.values.first { $0.type == "candidate-pair" && $0.values["nominated"] as? Bool == true }
        let roundTrip = (pair?.values["currentRoundTripTime"] as? NSNumber)?.doubleValue ?? 0
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        let seconds = Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec)
            + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1_000_000
        let now = Date()
        let cpu = (seconds - lastCPU.seconds) / max(0.1, now.timeIntervalSince(lastCPU.time)) * 100
        lastCPU = (now, seconds)
        onStatus("Phone is viewing: \(number("frameWidth")) × \(number("frameHeight")), \(number("framesPerSecond")) fps")
        print("mac fps=\(number("framesPerSecond")) size=\(number("frameWidth"))x\(number("frameHeight"))",
              "encoded=\(number("framesEncoded")) bytes=\(number("bytesSent")) rttMs=\(Int(roundTrip * 1000))",
              "cpu=\(Int(cpu))% encoder=\(video["encoderImplementation"] as? String ?? "?")")
    }

    private func decode<T: Decodable>(_ response: (status: Int, data: Data)) throws -> T {
        guard response.status == 200 else { throw Failure("Server replied \(response.status)") }
        return try JSONDecoder().decode(T.self, from: response.data)
    }

    @discardableResult
    private func call(_ method: String, _ path: String, _ body: [String: String]? = nil) async throws -> (status: Int, data: Data) {
        var request = URLRequest(url: base.appending(path: path))
        request.httpMethod = method
        request.timeoutInterval = 5
        if let body {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        return ((response as? HTTPURLResponse)?.statusCode ?? 0, data)
    }
}
