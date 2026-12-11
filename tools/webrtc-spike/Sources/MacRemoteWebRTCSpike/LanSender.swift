import CoreVideo
import Foundation
import WebRTC

private func waitFor<T>(_ action: (@escaping (T?, Error?) -> Void) -> Void) throws -> T {
    let semaphore = DispatchSemaphore(value: 0)
    var value: T?
    var error: Error?
    action { result, failure in
        value = result
        error = failure
        semaphore.signal()
    }
    guard semaphore.wait(timeout: .now() + 15) == .success else {
        throw NSError(domain: "MacRemoteSpike", code: 1, userInfo: [NSLocalizedDescriptionKey: "WebRTC operation timed out"])
    }
    if let error { throw error }
    guard let value else {
        throw NSError(domain: "MacRemoteSpike", code: 2, userInfo: [NSLocalizedDescriptionKey: "WebRTC returned no value"])
    }
    return value
}

private func waitForCompletion(_ action: (@escaping (Error?) -> Void) -> Void) throws {
    let semaphore = DispatchSemaphore(value: 0)
    var error: Error?
    action { failure in error = failure; semaphore.signal() }
    guard semaphore.wait(timeout: .now() + 15) == .success else {
        throw NSError(domain: "MacRemoteSpike", code: 3, userInfo: [NSLocalizedDescriptionKey: "WebRTC operation timed out"])
    }
    if let error { throw error }
}

private let demoPort = ProcessInfo.processInfo.environment["MACREMOTE_DEMO_PORT"].flatMap(UInt16.init) ?? 8788

private func request(_ method: String, _ path: String, token: String, body: [String: String]? = nil) throws -> (Int, Data) {
    var url = URLComponents(string: "http://127.0.0.1:\(demoPort)\(path)")!
    url.queryItems = [URLQueryItem(name: "token", value: token)]
    var request = URLRequest(url: url.url!)
    request.httpMethod = method
    request.timeoutInterval = 5
    if let body {
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    }
    let semaphore = DispatchSemaphore(value: 0)
    var data = Data()
    var response: URLResponse?
    var error: Error?
    URLSession.shared.dataTask(with: request) { received, result, failure in
        data = received ?? Data()
        response = result
        error = failure
        semaphore.signal()
    }.resume()
    guard semaphore.wait(timeout: .now() + 8) == .success else {
        throw NSError(domain: "MacRemoteSpike", code: 4, userInfo: [NSLocalizedDescriptionKey: "Signaling request timed out"])
    }
    if let error { throw error }
    return ((response as? HTTPURLResponse)?.statusCode ?? 0, data)
}

private func syntheticBuffer(frame: Int) throws -> CVPixelBuffer {
    let width = 640
    let height = 360
    var buffer: CVPixelBuffer?
    let attributes: [CFString: Any] = [
        kCVPixelBufferCGImageCompatibilityKey: true,
        kCVPixelBufferCGBitmapContextCompatibilityKey: true
    ]
    let status = CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA, attributes as CFDictionary, &buffer)
    guard status == kCVReturnSuccess, let buffer else {
        throw NSError(domain: "MacRemoteSpike", code: Int(status), userInfo: [NSLocalizedDescriptionKey: "Pixel buffer creation failed"])
    }
    CVPixelBufferLockBaseAddress(buffer, [])
    if let base = CVPixelBufferGetBaseAddress(buffer) {
        let bytes = base.assumingMemoryBound(to: UInt8.self)
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        for y in 0..<height {
            for x in 0..<width {
                let offset = y * stride + x * 4
                bytes[offset] = UInt8((x + frame * 5) % 256)
                bytes[offset + 1] = UInt8((y + frame * 3) % 256)
                bytes[offset + 2] = 80
                bytes[offset + 3] = 255
            }
        }
    }
    CVPixelBufferUnlockBaseAddress(buffer, [])
    return buffer
}

func runLanDemo() throws {
    let token: String
    if let provided = ProcessInfo.processInfo.environment["MACREMOTE_DEMO_TOKEN"], !provided.isEmpty {
        token = provided
    } else {
        let semaphore = DispatchSemaphore(value: 0)
        var tokenData = Data()
        URLSession.shared.dataTask(with: URL(string: "http://127.0.0.1:\(demoPort)/local-token")!) { data, _, _ in
            tokenData = data ?? Data()
            semaphore.signal()
        }.resume()
        guard semaphore.wait(timeout: .now() + 5) == .success,
              let payload = try? JSONSerialization.jsonObject(with: tokenData) as? [String: String],
              let fetched = payload["token"] else {
            throw NSError(domain: "MacRemoteSpike", code: 5, userInfo: [NSLocalizedDescriptionKey: "Start the LAN demo server first"])
        }
        token = fetched
    }
    let factory = RTCPeerConnectionFactory()
    let source = factory.videoSource(forScreenCast: true)
    source.adaptOutputFormat(toWidth: 640, height: 360, fps: 15)
    let capturer = RTCVideoCapturer(delegate: source)
    let track = factory.videoTrack(with: source, trackId: "synthetic-video")
    let configuration = RTCConfiguration()
    configuration.sdpSemantics = .unifiedPlan
    let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
    guard let peer = factory.peerConnection(with: configuration, constraints: constraints, delegate: nil),
          peer.add(track, streamIds: ["macremote-synthetic"]) != nil else {
        throw NSError(domain: "MacRemoteSpike", code: 6, userInfo: [NSLocalizedDescriptionKey: "Could not add video track"])
    }
    let offer: RTCSessionDescription = try waitFor { peer.offer(for: constraints, completionHandler: $0) }
    try waitForCompletion { peer.setLocalDescription(offer, completionHandler: $0) }
    let iceDeadline = Date().addingTimeInterval(15)
    while peer.iceGatheringState != .complete && Date() < iceDeadline { Thread.sleep(forTimeInterval: 0.1) }
    guard peer.iceGatheringState == .complete, let local = peer.localDescription else {
        throw NSError(domain: "MacRemoteSpike", code: 7, userInfo: [NSLocalizedDescriptionKey: "ICE gathering did not complete"])
    }
    let (posted, _) = try request("POST", "/offer", token: token, body: ["sdp": local.sdp])
    guard posted == 200 else { throw NSError(domain: "MacRemoteSpike", code: posted, userInfo: [NSLocalizedDescriptionKey: "Offer rejected"]) }
    print("Synthetic video offer ready. Open the URL printed by the Node server on your iPhone and tap Connect.")

    var answer: String?
    let answerDeadline = Date().addingTimeInterval(300)
    while answer == nil && Date() < answerDeadline {
        let (status, data) = try request("GET", "/answer", token: token)
        if status == 200 { answer = (try JSONSerialization.jsonObject(with: data) as? [String: String])?["sdp"] }
        if answer == nil { Thread.sleep(forTimeInterval: 0.25) }
    }
    guard let answer else {
        throw NSError(domain: "MacRemoteSpike", code: 8, userInfo: [NSLocalizedDescriptionKey: "No phone answer within 5 minutes"])
    }
    try waitForCompletion { peer.setRemoteDescription(RTCSessionDescription(type: .answer, sdp: answer), completionHandler: $0) }
    print("Phone answer applied. Sending synthetic frames for 30 seconds.")
    let start = Date()
    var frame = 0
    while Date().timeIntervalSince(start) < 30 {
        let buffer = try syntheticBuffer(frame: frame)
        let videoFrame = RTCVideoFrame(buffer: RTCCVPixelBuffer(pixelBuffer: buffer), rotation: ._0, timeStampNs: Int64(ProcessInfo.processInfo.systemUptime * 1_000_000_000))
        source.capturer(capturer, didCapture: videoFrame)
        frame += 1
        Thread.sleep(forTimeInterval: 1.0 / 15.0)
    }
    print("Sent \(frame) synthetic frames. Peer state: \(peer.connectionState.rawValue)")
    let statsSemaphore = DispatchSemaphore(value: 0)
    peer.statistics { report in
        for entry in report.statistics.values where entry.type == "outbound-rtp" || entry.type == "media-source" {
            print("\(entry.type) stats: \(entry.values)")
        }
        statsSemaphore.signal()
    }
    _ = statsSemaphore.wait(timeout: .now() + 5)
    peer.close()
}
