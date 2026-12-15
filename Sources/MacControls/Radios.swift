import Foundation
import CoreWLAN

public enum Radios {
    // MARK: Wi-Fi

    static func wifiInterface() throws -> CWInterface {
        guard let iface = CWWiFiClient.shared().interface() else { throw ControlError("no Wi-Fi interface") }
        return iface
    }

    public static func wifiOn() throws -> Bool { try wifiInterface().powerOn() }

    /// Network name. macOS only gives it to apps that have Location Services permission, so this is often nil.
    public static func wifiNetwork() -> String? { try? wifiInterface().ssid() }

    public static func setWifi(_ on: Bool) throws {
        try wifiInterface().setPower(on)
    }

    /// Turns Wi-Fi off and has a detached process turn it back on after `minutes`, even if this app quits.
    public static func wifiOff(forMinutes minutes: Int) throws {
        let name = try wifiInterface().interfaceName ?? "en0"
        let seconds = max(minutes, 1) * 60
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "nohup sh -c 'sleep \(seconds); /usr/sbin/networksetup -setairportpower \(name) on' >/dev/null 2>&1 &"]
        try p.run()
        p.waitUntilExit()
        try setWifi(false)
    }

    // MARK: Bluetooth (IOBluetooth private preference functions)

    public static func bluetoothOn() throws -> Bool {
        typealias Fn = @convention(c) () -> Int32
        guard let get = privateSymbol(Frameworks.ioBluetooth, "IOBluetoothPreferenceGetControllerPowerState", as: Fn.self)
        else { throw ControlError("Bluetooth not readable") }
        return get() != 0
    }

    public static func setBluetooth(_ on: Bool) throws {
        typealias Fn = @convention(c) (Int32) -> Void
        guard let set = privateSymbol(Frameworks.ioBluetooth, "IOBluetoothPreferenceSetControllerPowerState", as: Fn.self)
        else { throw ControlError("Bluetooth not settable") }
        set(on ? 1 : 0)
    }
}
