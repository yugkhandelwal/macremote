import AudioToolbox
import CoreAudio
import CoreGraphics
import Foundation

/// The Mac's volume and brightness, for the sliders on the phone. Not every output or display has a level that can be
/// set (a television over HDMI, many external displays); those are left out, and the phone offers step buttons instead.
@MainActor
final class Levels {
    private struct State { var volume: Float? = nil, muted: Bool? = nil, brightness: Float? = nil }

    /// Test mode keeps its own levels and leaves the real ones alone. MACREMOTE_LEVELS=none has nothing to set.
    private var pretend: State?

    init(testMode: Bool) {
        guard testMode else { return }
        let none = ProcessInfo.processInfo.environment["MACREMOTE_LEVELS"] == "none"
        pretend = none ? State() : State(volume: 0.6, muted: false, brightness: 0.8)
    }

    /// Sets what `message` asks for, then answers with how things are now.
    func answer(_ message: [String: Any], display: CGDirectDisplayID) -> [String: Any] {
        func level(_ key: String) -> Float? {
            guard let value = (message[key] as? NSNumber)?.floatValue, value.isFinite else { return nil }
            return min(1, max(0, value))
        }
        let volume = level("volume"), brightness = level("brightness"), muted = message["muted"] as? Bool
        if pretend != nil {
            if let volume, pretend?.volume != nil { pretend?.volume = volume; pretend?.muted = false; print("level volume \(volume)") }
            if let muted, pretend?.muted != nil { pretend?.muted = muted; print("level muted \(muted)") }
            if let brightness, pretend?.brightness != nil { pretend?.brightness = brightness; print("level brightness \(brightness)") }
        } else {
            if let volume { Self.setVolume(volume) }
            if let muted { Self.setMuted(muted) }
            if let brightness { Self.setBrightness(brightness, on: display) }
        }
        let now = pretend ?? State(volume: Self.volume(), muted: Self.muted(), brightness: Self.brightness(of: display))
        var reply: [String: Any] = [:]
        if let volume = now.volume { reply["volume"] = Double(volume) }
        if let muted = now.muted { reply["muted"] = muted }
        if let brightness = now.brightness { reply["brightness"] = Double(brightness) }
        return reply
    }

    // MARK: Volume

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    }

    private static func output() -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var device = AudioDeviceID(kAudioObjectUnknown), size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)
        return status == noErr && device != kAudioObjectUnknown ? device : nil
    }

    /// The output's property, if it has one that can be changed.
    private static func settable(_ selector: AudioObjectPropertySelector) -> (device: AudioDeviceID, address: AudioObjectPropertyAddress)? {
        guard let device = output() else { return nil }
        var address = address(selector), can: DarwinBoolean = false
        guard AudioObjectHasProperty(device, &address),
              AudioObjectIsPropertySettable(device, &address, &can) == noErr, can.boolValue else { return nil }
        return (device, address)
    }

    private static func read<Value>(_ selector: AudioObjectPropertySelector, _ empty: Value) -> Value? {
        guard case (let device, var address)? = settable(selector) else { return nil }
        var value = empty, size = UInt32(MemoryLayout<Value>.size)
        let status = withUnsafeMutablePointer(to: &value) { AudioObjectGetPropertyData(device, &address, 0, nil, &size, $0) }
        return status == noErr ? value : nil
    }

    private static func write<Value>(_ selector: AudioObjectPropertySelector, _ value: Value) {
        guard case (let device, var address)? = settable(selector) else { return }
        withUnsafePointer(to: value) { _ = AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<Value>.size), $0) }
    }

    private static func volume() -> Float? { read(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, Float32(0)) }
    private static func muted() -> Bool? { read(kAudioDevicePropertyMute, UInt32(0)).map { $0 != 0 } }

    /// Moving the volume turns sound back on, as the Mac's own keys do.
    private static func setVolume(_ value: Float) {
        write(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, Float32(value))
        if muted() == true { setMuted(false) }
    }

    private static func setMuted(_ on: Bool) { write(kAudioDevicePropertyMute, UInt32(on ? 1 : 0)) }

    // MARK: Brightness

    // macOS has no public way to read or set this. These are what its own brightness keys use; they're looked up as
    // the app runs, so a macOS without them only means no slider.
    private static let services = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
    private static func symbol<Function>(_ name: String, as type: Function.Type) -> Function? {
        services.flatMap { dlsym($0, name) }.map { unsafeBitCast($0, to: type) }
    }
    private static let canChange = symbol("DisplayServicesCanChangeBrightness", as: (@convention(c) (CGDirectDisplayID) -> Bool).self)
    private static let getBrightness = symbol("DisplayServicesGetBrightness", as: (@convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32).self)
    private static let setBrightness = symbol("DisplayServicesSetBrightness", as: (@convention(c) (CGDirectDisplayID, Float) -> Int32).self)

    private static func brightness(of display: CGDirectDisplayID) -> Float? {
        guard setBrightness != nil, canChange?(display) == true, let getBrightness else { return nil }
        var value: Float = 0
        return getBrightness(display, &value) == 0 && value.isFinite ? min(1, max(0, value)) : nil
    }

    private static func setBrightness(_ value: Float, on display: CGDirectDisplayID) {
        guard canChange?(display) == true else { return }
        _ = setBrightness?(display, value)
    }
}
