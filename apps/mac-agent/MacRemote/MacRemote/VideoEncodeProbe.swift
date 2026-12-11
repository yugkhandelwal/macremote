import CoreMedia
import CoreVideo
import Foundation
import VideoToolbox

private final class EncodedFrameResult {
    var bytes = 0
    var callbackStatus: OSStatus = noErr
}

enum VideoEncodeProbeError: LocalizedError {
    case failed(String, OSStatus)
    case noOutput

    var errorDescription: String? {
        switch self {
        case let .failed(step, status): "\(step) returned \(status)"
        case .noOutput: "Encoder returned no H.264 output"
        }
    }
}

enum VideoEncodeProbe {
    static func encodeSyntheticFrame() throws -> Int {
        let width = 640
        let height = 360
        let attributes: [CFString: Any] = [
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true
        ]
        var buffer: CVPixelBuffer?
        let createStatus = CVPixelBufferCreate(
            kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA,
            attributes as CFDictionary, &buffer
        )
        guard createStatus == kCVReturnSuccess, let buffer else {
            throw VideoEncodeProbeError.failed("CVPixelBufferCreate", createStatus)
        }
        CVPixelBufferLockBaseAddress(buffer, [])
        if let address = CVPixelBufferGetBaseAddress(buffer) {
            memset(address, 0x56, CVPixelBufferGetDataSize(buffer))
        }
        CVPixelBufferUnlockBaseAddress(buffer, [])

        let result = EncodedFrameResult()
        let callback: VTCompressionOutputCallback = { context, _, status, _, sample in
            guard let context else { return }
            let result = Unmanaged<EncodedFrameResult>.fromOpaque(context).takeUnretainedValue()
            guard status == noErr, let sample,
                  let block = CMSampleBufferGetDataBuffer(sample) else {
                result.callbackStatus = status
                return
            }
            result.bytes += CMBlockBufferGetDataLength(block)
        }
        var session: VTCompressionSession?
        let sessionStatus = VTCompressionSessionCreate(
            allocator: kCFAllocatorDefault,
            width: Int32(width),
            height: Int32(height),
            codecType: kCMVideoCodecType_H264,
            encoderSpecification: nil,
            imageBufferAttributes: nil,
            compressedDataAllocator: nil,
            outputCallback: callback,
            refcon: Unmanaged.passUnretained(result).toOpaque(),
            compressionSessionOut: &session
        )
        guard sessionStatus == noErr, let session else {
            throw VideoEncodeProbeError.failed("VTCompressionSessionCreate", sessionStatus)
        }
        defer { VTCompressionSessionInvalidate(session) }
        VTSessionSetProperty(session, key: kVTCompressionPropertyKey_RealTime, value: kCFBooleanTrue)
        VTSessionSetProperty(session, key: kVTCompressionPropertyKey_ProfileLevel, value: kVTProfileLevel_H264_Baseline_AutoLevel)
        let prepare = VTCompressionSessionPrepareToEncodeFrames(session)
        guard prepare == noErr else {
            throw VideoEncodeProbeError.failed("VTCompressionSessionPrepareToEncodeFrames", prepare)
        }
        let encode = VTCompressionSessionEncodeFrame(
            session,
            imageBuffer: buffer,
            presentationTimeStamp: CMTime(value: 0, timescale: 30),
            duration: CMTime(value: 1, timescale: 30),
            frameProperties: nil,
            sourceFrameRefcon: nil,
            infoFlagsOut: nil
        )
        guard encode == noErr else {
            throw VideoEncodeProbeError.failed("VTCompressionSessionEncodeFrame", encode)
        }
        let complete = VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: .invalid)
        guard complete == noErr else {
            throw VideoEncodeProbeError.failed("VTCompressionSessionCompleteFrames", complete)
        }
        guard result.callbackStatus == noErr else {
            throw VideoEncodeProbeError.failed("Encoder callback", result.callbackStatus)
        }
        guard result.bytes > 0 else { throw VideoEncodeProbeError.noOutput }
        return result.bytes
    }
}
