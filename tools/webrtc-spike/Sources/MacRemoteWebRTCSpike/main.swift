import Foundation
import WebRTC

if CommandLine.arguments.contains("--lan") {
    do {
        try runLanDemo()
    } catch {
        fputs("LAN video demo failed: \(error.localizedDescription)\n", stderr)
        exit(1)
    }
} else {
    let factory = RTCPeerConnectionFactory()
    let configuration = RTCConfiguration()
    configuration.sdpSemantics = .unifiedPlan
    let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
    let peer = factory.peerConnection(with: configuration, constraints: constraints, delegate: nil)
    print("WebRTC native peer factory: \(type(of: factory)); peer: \(type(of: peer))")
    print("Supported pixel formats: \(RTCCVPixelBuffer.supportedPixelFormats())")
}
