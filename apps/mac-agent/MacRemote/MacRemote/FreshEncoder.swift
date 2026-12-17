import Foundation
import VideoToolbox
import WebRTC

/// WebRTC negotiates H.264 level 3.1, which limits a frame to about 1184 × 768. The phone's hardware
/// decoder handles far more, so encode at level 5.2 (Retina resolution); the decoder reads the level from the stream.
final class SharpEncoderFactory: NSObject, RTCVideoEncoderFactory {
    private let base = RTCDefaultVideoEncoderFactory()

    func supportedCodecs() -> [RTCVideoCodecInfo] { base.supportedCodecs() }

    func createEncoder(_ info: RTCVideoCodecInfo) -> (any RTCVideoEncoder)? {
        guard info.name == kRTCVideoCodecH264Name, let level = info.parameters["profile-level-id"], level.count == 6 else {
            return base.createEncoder(info)
        }
        var parameters = info.parameters
        parameters["profile-level-id"] = level.prefix(4) + "34"
        return base.createEncoder(RTCVideoCodecInfo(name: info.name, parameters: parameters)).map(FreshEncoder.init)
    }
}

/// WebRTC's H.264 encoder, without its queue. When frames come faster than the Mac encodes them, WebRTC's own encoder
/// works through all of them, each later than the one before. This one encodes one at a time and keeps only the newest
/// of those waiting, so the phone never watches the past.
final class FreshEncoder: NSObject, RTCVideoEncoder, @unchecked Sendable {
    private struct Job {
        let frame: RTCVideoFrame
        let info: (any RTCCodecSpecificInfo)?
        var types: [NSNumber]
    }

    /// Frames with more than this many macroblocks take longer than a 60th of a second unless speed comes first.
    private static let heavyMacroblocks = CaptureSize.sharpMacroblocks * 5 / 4
    /// The encoder may drop a frame without a word. After this long, stop waiting for it.
    private static let lostAfter = 250_000_000 as UInt64

    private let base: any RTCVideoEncoder
    /// Every call to `base` is made here, one at a time.
    private let queue = DispatchQueue(label: "MacRemote.encoder", qos: .userInteractive)
    private var waiting: Job?
    private var busy: (timeStamp: UInt32, since: UInt64)?
    private var isOpen = false
    private var tuned: UnsafeRawPointer?

    init(_ base: any RTCVideoEncoder) { self.base = base }

    func setCallback(_ callback: RTCVideoEncoderCallback?) {
        guard let callback else { return queue.sync { base.setCallback(nil) } }
        let wrapped: RTCVideoEncoderCallback = { [weak self] image, info in
            let timeStamp = image.timeStamp
            let sent = callback(image, info)
            self?.queue.async { self?.finished(timeStamp) }
            return sent
        }
        queue.sync { base.setCallback(wrapped) }
    }

    func startEncode(with settings: RTCVideoEncoderSettings, numberOfCores: Int32) -> Int {
        queue.sync {
            (waiting, busy, tuned) = (nil, nil, nil)
            isOpen = true
            let result = base.startEncode(with: settings, numberOfCores: numberOfCores)
            tune(width: Int(settings.width), height: Int(settings.height))
            return result
        }
    }

    func release() -> Int {
        queue.sync {
            isOpen = false
            (waiting, busy, tuned) = (nil, nil, nil)
            return base.release()
        }
    }

    func encode(_ frame: RTCVideoFrame, codecSpecificInfo info: (any RTCCodecSpecificInfo)?, frameTypes: [NSNumber]) -> Int {
        queue.sync {
            var job = Job(frame: frame, info: info, types: frameTypes)
            if let busy, DispatchTime.now().uptimeNanoseconds - busy.since < Self.lostAfter {
                // A key frame somebody asked for is still owed when its frame gives way to a newer one.
                let key = NSNumber(value: RTCFrameType.videoFrameKey.rawValue)
                if let waiting, waiting.types.contains(key) { job.types = waiting.types }
                waiting = job
                return 0
            }
            waiting = nil
            return start(job)
        }
    }

    private func start(_ job: Job) -> Int {
        busy = (UInt32(bitPattern: job.frame.timeStamp), DispatchTime.now().uptimeNanoseconds)
        let result = base.encode(job.frame, codecSpecificInfo: job.info, frameTypes: job.types)
        if result != 0 { busy = nil }
        return result
    }

    private func finished(_ timeStamp: UInt32) {
        // One given up on may still arrive; it says nothing about the one being encoded now.
        guard isOpen, busy?.timeStamp == timeStamp else { return }
        busy = nil
        guard let job = waiting else { return }
        waiting = nil
        _ = start(job)
    }

    /// Asks macOS to put speed before quality for large frames. WebRTC has no setting for it and keeps its session to
    /// itself, so this reads it from there; if that ever changes, encoding goes on as WebRTC set it up.
    private func tune(width: Int, height: Int) {
        guard width * height > Self.heavyMacroblocks * 256, let object = base as? NSObject,
              let variable = class_getInstanceVariable(type(of: object), "_compressionSession"),
              let encoding = ivar_getTypeEncoding(variable), String(cString: encoding).hasPrefix("^{OpaqueVTCompressionSession") else { return }
        let place = Unmanaged.passUnretained(object).toOpaque() + ivar_getOffset(variable)
        guard let pointer = place.load(as: UnsafeRawPointer?.self), pointer != tuned else { return }
        tuned = pointer
        let session = Unmanaged<VTCompressionSession>.fromOpaque(pointer).takeUnretainedValue()
        let status = VTSessionSetProperty(session, key: kVTCompressionPropertyKey_PrioritizeEncodingSpeedOverQuality, value: kCFBooleanTrue)
        print("encoder \(width)x\(height) speed first: \(status == noErr ? "yes" : "no (\(status))")")
    }

    func setBitrate(_ bitrateKbit: UInt32, framerate: UInt32) -> Int32 {
        queue.sync { base.setBitrate(bitrateKbit, framerate: framerate) }
    }

    func implementationName() -> String { base.implementationName() }
    func scalingSettings() -> RTCVideoEncoderQpThresholds? { base.scalingSettings() }
    var resolutionAlignment: Int { base.resolutionAlignment }
    var applyAlignmentToAllSimulcastLayers: Bool { base.applyAlignmentToAllSimulcastLayers }
    var supportsNativeHandle: Bool { base.supportsNativeHandle }
}
