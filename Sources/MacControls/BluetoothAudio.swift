import Foundation
import IOBluetooth

/// Paired Bluetooth headphones and speakers, so the phone can switch to one that isn't connected yet.
enum BluetoothAudio {
    static func normalized(_ s: String) -> String {
        s.lowercased().filter { $0.isHexDigit }
    }

    static func pairedNotConnected() -> [AudioDevice] {
        guard (try? Radios.bluetoothOn()) == true,
              let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] else { return [] }
        return paired.compactMap { d in
            guard d.deviceClassMajor == BluetoothDeviceClassMajor(kBluetoothDeviceClassMajorAudio), !d.isConnected(),
                  let address = d.addressString, let name = d.name else { return nil }
            return AudioDevice(id: "bt:\(address)", name: name, kind: "bluetooth", connected: false)
        }
        .sorted { $0.name < $1.name }
    }

    /// Blocks until the connection is up or fails (headphones in their case, a speaker that's off).
    static func connect(_ address: String) throws {
        guard let d = IOBluetoothDevice(addressString: address) else { throw ControlError("unknown Bluetooth device") }
        if d.isConnected() { return }
        let err = d.openConnection()
        guard err == kIOReturnSuccess else {
            throw ControlError("couldn't connect to \(d.name ?? "it"). Is it on and nearby?")
        }
    }
}
