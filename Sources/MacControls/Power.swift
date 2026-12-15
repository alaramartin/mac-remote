import Foundation
import IOKit.ps
import IOKit.pwr_mgt
import CoreGraphics

public struct Battery: Codable, Equatable {
    public var percent: Int
    public var charging: Bool
    public var pluggedIn: Bool
    public var minutesLeft: Int?
}

public enum Power {
    public static func battery() -> Battery? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for src in list {
            guard let d = IOPSGetPowerSourceDescription(info, src)?.takeUnretainedValue() as? [String: Any],
                  (d[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType else { continue }
            let cur = d[kIOPSCurrentCapacityKey] as? Int ?? 0
            let max = d[kIOPSMaxCapacityKey] as? Int ?? 100
            let state = d[kIOPSPowerSourceStateKey] as? String
            let left = d[kIOPSTimeToEmptyKey] as? Int
            return Battery(
                percent: max > 0 ? cur * 100 / max : cur,
                charging: d[kIOPSIsChargingKey] as? Bool ?? false,
                pluggedIn: state == kIOPSACPowerValue,
                minutesLeft: (left ?? -1) > 0 ? left : nil)
        }
        return nil
    }

    // MARK: Low Power Mode

    public static func lowPowerMode() -> Bool { ProcessInfo.processInfo.isLowPowerModeEnabled }

    /// Needs the sudoers rule from scripts/install-sudoers.sh; sudo is run with -n so it never prompts.
    public static func setLowPowerMode(_ on: Bool) throws {
        let r = try run("/usr/bin/sudo", ["-n", "/usr/bin/pmset", "-a", "lowpowermode", on ? "1" : "0"])
        guard r.status == 0 else {
            throw ControlError("pmset failed: \(r.output). Run scripts/install-sudoers.sh once to allow it.")
        }
    }

    // MARK: Lock, sleep

    public static func screenLocked() -> Bool {
        guard let d = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return d["CGSSessionScreenIsLocked"] as? Bool ?? false
    }

    public static func lock() throws {
        typealias Fn = @convention(c) () -> Int32
        guard let lock = privateSymbol(Frameworks.login, "SACLockScreenImmediate", as: Fn.self)
        else { throw ControlError("lock not available") }
        let err = lock()
        guard err == 0 else { throw ControlError("lock failed (\(err))") }
    }

    public static func displaySleep() throws { try run("/usr/bin/pmset", ["displaysleepnow"]) }
    public static func screenSaver() throws {
        try run("/usr/bin/open", ["-a", "/System/Library/CoreServices/ScreenSaverEngine.app"])
    }
    public static func sleep() throws { try run("/usr/bin/pmset", ["sleepnow"]) }

    // MARK: Keep awake (lid open)

    nonisolated(unsafe) static var assertion: IOPMAssertionID = 0

    public static var keepingAwake: Bool { assertion != 0 }

    /// Stops idle sleep while this process runs. Closing the lid still sleeps the Mac.
    public static func setKeepAwake(_ on: Bool) throws {
        if on, assertion == 0 {
            var id: IOPMAssertionID = 0
            let err = IOPMAssertionCreateWithName(
                kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                "Mac Remote: keep awake" as CFString, &id)
            guard err == kIOReturnSuccess else { throw ControlError("keep awake failed (\(err))") }
            assertion = id
        } else if !on, assertion != 0 {
            IOPMAssertionRelease(assertion)
            assertion = 0
        }
    }
}
