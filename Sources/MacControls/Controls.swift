import Foundation

/// Everything the phone shows. Fields are nil when the Mac can't read them right now.
public struct MacState: Codable, Equatable {
    public var volume: Double?
    public var muted: Bool?
    public var output: String?
    public var outputID: String?
    public var outputs: [AudioDevice]
    public var input: String?
    public var inputID: String?
    public var inputs: [AudioDevice]
    public var brightness: Double?
    public var keyboardBrightness: Double?
    public var nightShift: Bool?
    public var darkMode: Bool?
    public var wifi: Bool?
    public var wifiNetwork: String?
    public var bluetooth: Bool?
    public var lowPowerMode: Bool
    public var keepAwake: Bool
    public var locked: Bool
    public var displayAsleep: Bool
    public var screenSaverRunning: Bool
    public var battery: Battery?
    /// App names of the notifications on screen.
    public var notifications: [String]

    public static func read() -> MacState {
        MacState(
            volume: (try? Audio.volume()) ?? nil,
            muted: (try? Audio.muted()) ?? nil,
            output: try? Audio.outputName(),
            outputID: Audio.outputID(),
            outputs: Audio.outputs(),
            input: Audio.inputName(),
            inputID: Audio.inputID(),
            inputs: Audio.inputs(),
            brightness: try? Display.brightness(),
            keyboardBrightness: try? Display.keyboardBrightness(),
            nightShift: try? Display.nightShift(),
            darkMode: try? Display.darkMode(),
            wifi: try? Radios.wifiOn(),
            wifiNetwork: Radios.wifiNetwork(),
            bluetooth: try? Radios.bluetoothOn(),
            lowPowerMode: Power.lowPowerMode(),
            keepAwake: Power.keepingAwake,
            locked: Power.screenLocked(),
            displayAsleep: Power.displayAsleep(),
            screenSaverRunning: Power.screenSaverRunning(),
            battery: Power.battery(),
            notifications: Notifications.onScreen())
    }
}

/// The fixed list of things the phone may ask for. Nothing else can run.
public enum Command: Codable, Equatable, Sendable {
    case volume(Double)
    case mute(Bool)
    case brightness(Double)
    case keyboardBrightness(Double)
    case nightShift(Bool)
    case darkMode(Bool)
    case wifiOffFor(minutes: Int)
    case wifiOn
    case bluetooth(Bool)
    case lowPowerMode(Bool)
    case keepAwake(Bool)
    case lock
    case displayOff(Bool)
    case screenSaver(Bool)
    case sleep
    case media(MediaCommand)
    /// Text for the Mac Remote app to show in the middle of the screen.
    case message(String)
    case hideMessage
    /// Default speaker or microphone, by AudioDevice.id. A Bluetooth output may take seconds to connect.
    case output(String)
    case input(String)
    /// Keeps the message up while true. The phone renews it every second while the button is held.
    case holdMessage(Bool)
    /// Moves the notification banners and alerts on screen into Notification Center.
    case dismissNotifications

    public func apply() throws {
        switch self {
        case .volume(let v): try Audio.setVolume(v)
        case .mute(let on): try Audio.setMuted(on)
        case .brightness(let v): try Display.setBrightness(v)
        case .keyboardBrightness(let v): try Display.setKeyboardBrightness(v)
        case .nightShift(let on): try Display.setNightShift(on)
        case .darkMode(let on): try Display.setDarkMode(on)
        case .wifiOffFor(let m): try Radios.wifiOff(forMinutes: m)
        case .wifiOn: try Radios.setWifi(true)
        case .bluetooth(let on): try Radios.setBluetooth(on)
        case .lowPowerMode(let on): try Power.setLowPowerMode(on)
        case .keepAwake(let on): try Power.setKeepAwake(on)
        case .lock: try Power.lock()
        case .displayOff(let off): try Power.setDisplayOff(off)
        case .screenSaver(let on): try Power.setScreenSaver(on)
        case .sleep: try Power.sleep()
        case .media(let c): try Media.send(c)
        case .output(let id): try Audio.setOutput(id)
        case .input(let id): try Audio.setInput(id)
        case .dismissNotifications: try Notifications.dismiss()
        case .message, .hideMessage, .holdMessage: break   // drawn by the Mac Remote app, nothing to change in macOS
        }
    }
}
