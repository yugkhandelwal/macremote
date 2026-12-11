import CoreMedia
import CoreVideo
import Foundation
import VideoToolbox

func fail(_ message: String) -> Never {
    fputs("H.264 probe failed: \(message)\n", stderr)
    exit(1)
}

final class EncodeResult {
    var bytes = 0
    var error: String?
}

let width = 640
let height = 360
let attributes: [CFString: Any] = [
    kCVPixelBufferCGImageCompatibilityKey: true,
    kCVPixelBufferCGBitmapContextCompatibilityKey: true
]
var pixelBuffer: CVPixelBuffer?
let createStatus = CVPixelBufferCreate(
    kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA,
    attributes as CFDictionary, &pixelBuffer
)
guard createStatus == kCVReturnSuccess, let pixelBuffer else {
    fail("CVPixelBufferCreate returned \(createStatus)")
}

CVPixelBufferLockBaseAddress(pixelBuffer, [])
if let address = CVPixelBufferGetBaseAddress(pixelBuffer) {
    memset(address, 0x56, CVPixelBufferGetDataSize(pixelBuffer))
}
CVPixelBufferUnlockBaseAddress(pixelBuffer, [])

let result = EncodeResult()
let callback: VTCompressionOutputCallback = { context, _, status, _, sampleBuffer in
    guard let context else { return }
    let result = Unmanaged<EncodeResult>.fromOpaque(context).takeUnretainedValue()
    guard status == noErr, let sampleBuffer,
          let block = CMSampleBufferGetDataBuffer(sampleBuffer) else {
        result.error = "Encoder callback failed: \(status)"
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
    fail("VTCompressionSessionCreate returned \(sessionStatus)")
}
defer { VTCompressionSessionInvalidate(session) }

VTSessionSetProperty(session, key: kVTCompressionPropertyKey_RealTime, value: kCFBooleanTrue)
VTSessionSetProperty(session, key: kVTCompressionPropertyKey_ProfileLevel, value: kVTProfileLevel_H264_Baseline_AutoLevel)
let prepareStatus = VTCompressionSessionPrepareToEncodeFrames(session)
guard prepareStatus == noErr else { fail("Prepare returned \(prepareStatus)") }

let start = CFAbsoluteTimeGetCurrent()
let encodeStatus = VTCompressionSessionEncodeFrame(
    session,
    imageBuffer: pixelBuffer,
    presentationTimeStamp: CMTime(value: 0, timescale: 30),
    duration: CMTime(value: 1, timescale: 30),
    frameProperties: nil,
    sourceFrameRefcon: nil,
    infoFlagsOut: nil
)
guard encodeStatus == noErr else { fail("Encode returned \(encodeStatus)") }
let completeStatus = VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: .invalid)
guard completeStatus == noErr, result.error == nil, result.bytes > 0 else {
    fail("No encoded H.264 output: \(result.error ?? String(completeStatus))")
}
let elapsedMs = Int((CFAbsoluteTimeGetCurrent() - start) * 1000)
print("H.264 synthetic frame: \(width)x\(height), \(result.bytes) bytes, \(elapsedMs) ms")
