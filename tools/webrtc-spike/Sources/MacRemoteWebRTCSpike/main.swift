import Foundation
import WebRTC

let factory = RTCPeerConnectionFactory()
let configuration = RTCConfiguration()
configuration.sdpSemantics = .unifiedPlan
let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
let peer = factory.peerConnection(
    with: configuration,
    constraints: constraints,
    delegate: nil
)
print("WebRTC native peer factory: \(type(of: factory)); peer: \(type(of: peer))")
