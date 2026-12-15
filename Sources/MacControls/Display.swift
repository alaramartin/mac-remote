import Foundation
import CoreGraphics

public enum Display {
    typealias GetBrightness = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    typealias SetBrightness = @convention(c) (CGDirectDisplayID, Float) -> Int32

    static func builtInDisplay() throws -> CGDirectDisplayID {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        CGGetOnlineDisplayList(16, &ids, &count)
        guard let id = ids.prefix(Int(count)).first(where: { CGDisplayIsBuiltin($0) != 0 }) else {
            throw ControlError("no built-in display (lid closed?)")
        }
        return id
    }

    /// Built-in display brightness from 0 to 1.
    public static func brightness() throws -> Double {
        guard let get = privateSymbol(Frameworks.displayServices, "DisplayServicesGetBrightness", as: GetBrightness.self)
        else { throw ControlError("DisplayServices not available") }
        var v: Float = 0
        let err = get(try builtInDisplay(), &v)
        guard err == 0 else { throw ControlError("read brightness failed (\(err))") }
        return Double(v)
    }

    public static func setBrightness(_ value: Double) throws {
        guard let set = privateSymbol(Frameworks.displayServices, "DisplayServicesSetBrightness", as: SetBrightness.self)
        else { throw ControlError("DisplayServices not available") }
        let err = set(try builtInDisplay(), Float(min(max(value, 0), 1)))
        guard err == 0 else { throw ControlError("set brightness failed (\(err))") }
    }

    // MARK: Keyboard backlight (CoreBrightness KeyboardBrightnessClient)

    static func keyboardClient() throws -> NSObject {
        loadPrivateFramework(Frameworks.coreBrightness)
        guard let cls = NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type else {
            throw ControlError("KeyboardBrightnessClient not available")
        }
        return cls.init()
    }

    static func keyboardID(_ client: NSObject) -> UInt64 {
        let sel = NSSelectorFromString("copyKeyboardBacklightIDs")
        if client.responds(to: sel),
           let ids = client.perform(sel)?.takeRetainedValue() as? [NSNumber],
           let first = ids.first {
            return first.uint64Value
        }
        return 1
    }

    public static func keyboardBrightness() throws -> Double {
        let client = try keyboardClient()
        let sel = NSSelectorFromString("brightnessForKeyboard:")
        guard client.responds(to: sel) else { throw ControlError("keyboard brightness not readable") }
        typealias Fn = @convention(c) (NSObject, Selector, UInt64) -> Float
        let fn = unsafeBitCast(client.method(for: sel), to: Fn.self)
        return Double(fn(client, sel, keyboardID(client)))
    }

    public static func setKeyboardBrightness(_ value: Double) throws {
        let client = try keyboardClient()
        let sel = NSSelectorFromString("setBrightness:forKeyboard:")
        guard client.responds(to: sel) else { throw ControlError("keyboard brightness not settable") }
        typealias Fn = @convention(c) (NSObject, Selector, Float, UInt64) -> Bool
        let fn = unsafeBitCast(client.method(for: sel), to: Fn.self)
        guard fn(client, sel, Float(min(max(value, 0), 1)), keyboardID(client)) else {
            throw ControlError("set keyboard brightness failed")
        }
    }

    // MARK: Night Shift (CoreBrightness CBBlueLightClient)

    static func blueLightClient() throws -> NSObject {
        loadPrivateFramework(Frameworks.coreBrightness)
        guard let cls = NSClassFromString("CBBlueLightClient") as? NSObject.Type else {
            throw ControlError("Night Shift not available")
        }
        return cls.init()
    }

    /// Whether Night Shift is on right now.
    public static func nightShift() throws -> Bool {
        let client = try blueLightClient()
        let sel = NSSelectorFromString("getBlueLightStatus:")
        typealias Fn = @convention(c) (NSObject, Selector, UnsafeMutableRawPointer) -> Bool
        let fn = unsafeBitCast(client.method(for: sel), to: Fn.self)
        // Status struct: BOOL active, BOOL enabled, BOOL sunSchedulePermitted, int mode, schedule, flags, BOOL available.
        let buf = UnsafeMutableRawPointer.allocate(byteCount: 64, alignment: 8)
        defer { buf.deallocate() }
        buf.initializeMemory(as: UInt8.self, repeating: 0, count: 64)
        guard fn(client, sel, buf) else { throw ControlError("read Night Shift failed") }
        return buf.load(fromByteOffset: 1, as: Bool.self)
    }

    public static func setNightShift(_ on: Bool) throws {
        let client = try blueLightClient()
        let sel = NSSelectorFromString("setEnabled:")
        typealias Fn = @convention(c) (NSObject, Selector, Bool) -> Bool
        let fn = unsafeBitCast(client.method(for: sel), to: Fn.self)
        guard fn(client, sel, on) else { throw ControlError("set Night Shift failed") }
    }

    // MARK: Dark mode (SkyLight)

    public static func darkMode() throws -> Bool {
        typealias Fn = @convention(c) () -> Bool
        guard let get = privateSymbol(Frameworks.skyLight, "SLSGetAppearanceThemeLegacy", as: Fn.self)
        else { throw ControlError("dark mode not readable") }
        return get()
    }

    public static func setDarkMode(_ on: Bool) throws {
        typealias Fn = @convention(c) (Bool) -> Void
        guard let set = privateSymbol(Frameworks.skyLight, "SLSSetAppearanceThemeLegacy", as: Fn.self)
        else { throw ControlError("dark mode not settable") }
        set(on)
    }
}
