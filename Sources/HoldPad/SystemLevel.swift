import AudioToolbox
import CoreAudio
import CoreGraphics
import CTrackpad
import HoldPadCore

/// Reads and changes volume and brightness. Every level runs from 0 to 1.
enum SystemLevel {
    /// The current level, or nil when it can't be controlled, such as volume over HDMI.
    static func read(_ control: SliderControl) -> Double? {
        switch control {
        case .volume: return volume()
        case .brightness: return brightness()
        case .off: return nil
        }
    }

    static func write(_ control: SliderControl, _ level: Double) {
        switch control {
        case .volume: setVolume(level)
        case .brightness: setBrightness(level)
        case .off: break
        }
    }

    // MARK: Volume

    private static func address(
        _ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioDevicePropertyScopeOutput
    ) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func outputDevice() -> AudioObjectID? {
        var property = address(kAudioHardwarePropertyDefaultOutputDevice, scope: kAudioObjectPropertyScopeGlobal)
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &property, 0, nil, &size, &device)
        return status == noErr && device != kAudioObjectUnknown ? device : nil
    }

    private static func volume() -> Double? {
        guard let device = outputDevice() else { return nil }
        var property = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
        var value = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        let status = AudioObjectGetPropertyData(device, &property, 0, nil, &size, &value)
        return status == noErr ? Double(value) : nil
    }

    private static func setVolume(_ level: Double) {
        guard let device = outputDevice() else { return }
        var property = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
        var value = Float32(level)
        _ = AudioObjectSetPropertyData(device, &property, 0, nil, UInt32(MemoryLayout<Float32>.size), &value)

        // Turning the volume up should be heard, so take the sound off mute.
        if level > 0 {
            var mute = address(kAudioDevicePropertyMute)
            var off = UInt32(0)
            _ = AudioObjectSetPropertyData(device, &mute, 0, nil, UInt32(MemoryLayout<UInt32>.size), &off)
        }
    }

    // MARK: Brightness

    /// The Mac's own screen. External screens need a different method, which HoldPad doesn't have yet.
    private static func builtInDisplay() -> CGDirectDisplayID? {
        var displays = [CGDirectDisplayID](repeating: 0, count: 16)
        var count = UInt32(0)
        guard CGGetOnlineDisplayList(UInt32(displays.count), &displays, &count) == .success else { return nil }
        return displays.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 }
    }

    private static func brightness() -> Double? {
        guard let display = builtInDisplay() else { return nil }
        var value = Float(0)
        return HPGetBrightness(display, &value) == 0 ? Double(value) : nil
    }

    private static func setBrightness(_ level: Double) {
        guard let display = builtInDisplay() else { return }
        _ = HPSetBrightness(display, Float(level))
    }
}
