import CoreAudio
import AudioToolbox

public enum Audio {
    static func defaultOutputDevice() throws -> AudioObjectID {
        var id = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        let err = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id)
        guard err == noErr, id != kAudioObjectUnknown else { throw ControlError("no output device (\(err))") }
        return id
    }

    static let volumeAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
        mScope: kAudioDevicePropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain)

    static let muteAddress = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyMute,
        mScope: kAudioDevicePropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain)

    /// Output volume from 0 to 1, or nil if the device has no volume control (some HDMI outputs).
    public static func volume() throws -> Double? {
        let dev = try defaultOutputDevice()
        var addr = volumeAddress
        guard AudioObjectHasProperty(dev, &addr) else { return nil }
        var v = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        let err = AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &v)
        guard err == noErr else { throw ControlError("read volume failed (\(err))") }
        return Double(v)
    }

    public static func setVolume(_ value: Double) throws {
        let dev = try defaultOutputDevice()
        var addr = volumeAddress
        guard AudioObjectHasProperty(dev, &addr) else { throw ControlError("this output has no volume control") }
        var v = Float32(min(max(value, 0), 1))
        let err = AudioObjectSetPropertyData(dev, &addr, 0, nil, UInt32(MemoryLayout<Float32>.size), &v)
        guard err == noErr else { throw ControlError("set volume failed (\(err))") }
    }

    public static func muted() throws -> Bool? {
        let dev = try defaultOutputDevice()
        var addr = muteAddress
        guard AudioObjectHasProperty(dev, &addr) else { return nil }
        var m = UInt32(0)
        var size = UInt32(MemoryLayout<UInt32>.size)
        let err = AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &m)
        guard err == noErr else { throw ControlError("read mute failed (\(err))") }
        return m != 0
    }

    public static func setMuted(_ on: Bool) throws {
        let dev = try defaultOutputDevice()
        var addr = muteAddress
        guard AudioObjectHasProperty(dev, &addr) else { throw ControlError("this output can't be muted") }
        var m = UInt32(on ? 1 : 0)
        let err = AudioObjectSetPropertyData(dev, &addr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &m)
        guard err == noErr else { throw ControlError("set mute failed (\(err))") }
    }

    /// Name of the current output device, e.g. "MacBook Pro Speakers".
    public static func outputName() throws -> String {
        let dev = try defaultOutputDevice()
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioObjectPropertyName,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let err = AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &name)
        guard err == noErr, let name else { throw ControlError("read output name failed (\(err))") }
        return name.takeRetainedValue() as String
    }
}
