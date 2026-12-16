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

// MARK: Output and input devices

/// A speaker or microphone the Mac can use, as the phone lists it.
public struct AudioDevice: Codable, Equatable {
    /// CoreAudio's device UID, or "bt:<address>" for a paired Bluetooth device that isn't connected yet.
    public var id: String
    public var name: String
    /// builtIn, bluetooth, usb, hdmi, airplay, virtual or other
    public var kind: String
    public var connected: Bool
}

extension Audio {
    static let system = AudioObjectID(kAudioObjectSystemObject)

    static func address(_ selector: AudioObjectPropertySelector,
                        _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    static func deviceIDs() -> [AudioObjectID] {
        var addr = address(kAudioHardwarePropertyDevices)
        var size = UInt32(0)
        guard AudioObjectGetPropertyDataSize(system, &addr, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &addr, 0, nil, &size, &ids) == noErr else { return [] }
        return ids
    }

    static func string(_ dev: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var addr = address(selector)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &value) == noErr, let value else { return nil }
        return value.takeRetainedValue() as String
    }

    static func uint32(_ dev: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32? {
        var addr = address(selector)
        var value = UInt32(0)
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }

    /// Number of channels the device has in one direction; 0 means it can't play (or record).
    static func channels(_ dev: AudioObjectID, _ scope: AudioObjectPropertyScope) -> Int {
        var addr = address(kAudioDevicePropertyStreamConfiguration, scope)
        var size = UInt32(0)
        guard AudioObjectGetPropertyDataSize(dev, &addr, 0, nil, &size) == noErr, size > 0 else { return 0 }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { raw.deallocate() }
        let list = raw.bindMemory(to: AudioBufferList.self, capacity: 1)
        guard AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, list) == noErr else { return 0 }
        return UnsafeMutableAudioBufferListPointer(list).reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    static func kind(_ dev: AudioObjectID) -> String {
        switch uint32(dev, kAudioDevicePropertyTransportType) ?? 0 {
        case kAudioDeviceTransportTypeBuiltIn: "builtIn"
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: "bluetooth"
        case kAudioDeviceTransportTypeUSB: "usb"
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: "hdmi"
        case kAudioDeviceTransportTypeAirPlay: "airplay"
        case kAudioDeviceTransportTypeVirtual: "virtual"
        case kAudioDeviceTransportTypeAggregate, kAudioDeviceTransportTypeAutoAggregate: "aggregate"
        default: "other"
        }
    }

    /// Devices that can play (output) or record (input), built-in first. Hidden and aggregate devices are left out.
    static func devices(_ scope: AudioObjectPropertyScope) -> [(id: AudioObjectID, device: AudioDevice)] {
        deviceIDs().compactMap { dev -> (AudioObjectID, AudioDevice)? in
            guard channels(dev, scope) > 0, uint32(dev, kAudioDevicePropertyIsHidden) != 1,
                  let uid = string(dev, kAudioDevicePropertyDeviceUID),
                  let name = string(dev, kAudioObjectPropertyName) else { return nil }
            let k = kind(dev)
            guard k != "aggregate" else { return nil }
            return (dev, AudioDevice(id: uid, name: name, kind: k, connected: true))
        }
        .sorted { ($0.1.kind == "builtIn" ? 0 : 1, $0.1.name) < ($1.1.kind == "builtIn" ? 0 : 1, $1.1.name) }
    }

    static func defaultDevice(_ selector: AudioObjectPropertySelector) -> AudioObjectID? {
        var addr = address(selector)
        var id = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &addr, 0, nil, &size, &id) == noErr, id != kAudioObjectUnknown else { return nil }
        return id
    }

    static func setDefault(_ selector: AudioObjectPropertySelector, to dev: AudioObjectID) throws {
        var addr = address(selector)
        var id = dev
        let err = AudioObjectSetPropertyData(system, &addr, 0, nil, UInt32(MemoryLayout<AudioObjectID>.size), &id)
        guard err == noErr else { throw ControlError("couldn't switch device (\(err))") }
    }

    /// Speakers and headphones: connected ones, then paired Bluetooth ones that can be connected.
    public static func outputs() -> [AudioDevice] {
        let connected = devices(kAudioDevicePropertyScopeOutput).map(\.device)
        return connected + BluetoothAudio.pairedNotConnected()
    }

    public static func inputs() -> [AudioDevice] { devices(kAudioDevicePropertyScopeInput).map(\.device) }

    public static func outputID() -> String? {
        defaultDevice(kAudioHardwarePropertyDefaultOutputDevice).flatMap { string($0, kAudioDevicePropertyDeviceUID) }
    }

    public static func inputID() -> String? {
        defaultDevice(kAudioHardwarePropertyDefaultInputDevice).flatMap { string($0, kAudioDevicePropertyDeviceUID) }
    }

    public static func inputName() -> String? {
        defaultDevice(kAudioHardwarePropertyDefaultInputDevice).flatMap { string($0, kAudioObjectPropertyName) }
    }

    /// Plays sound through this device. A "bt:" id connects the Bluetooth device first and waits for it
    /// to show up as a speaker, so this can take several seconds: don't call it on the main thread.
    public static func setOutput(_ id: String) throws {
        if id.hasPrefix("bt:") {
            let address = String(id.dropFirst(3))
            try BluetoothAudio.connect(address)
            let key = BluetoothAudio.normalized(address)
            for _ in 0..<40 {
                if let match = devices(kAudioDevicePropertyScopeOutput)
                    .first(where: { BluetoothAudio.normalized($0.device.id).contains(key) }) {
                    return try setDefault(kAudioHardwarePropertyDefaultOutputDevice, to: match.id)
                }
                Thread.sleep(forTimeInterval: 0.25)
            }
            throw ControlError("connected, but it didn't show up as a speaker")
        }
        guard let match = devices(kAudioDevicePropertyScopeOutput).first(where: { $0.device.id == id })
        else { throw ControlError("that output isn't available") }
        try setDefault(kAudioHardwarePropertyDefaultOutputDevice, to: match.id)
    }

    public static func setInput(_ id: String) throws {
        guard let match = devices(kAudioDevicePropertyScopeInput).first(where: { $0.device.id == id })
        else { throw ControlError("that microphone isn't available") }
        try setDefault(kAudioHardwarePropertyDefaultInputDevice, to: match.id)
    }
}
