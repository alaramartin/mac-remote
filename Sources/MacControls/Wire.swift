import Foundation

/// Commands as the relay sends them: {"action": "volume", "value": 0.4}.
public struct WireCommand: Decodable {
    public let action: String
    public let value: WireValue?

    public enum WireValue: Decodable {
        case number(Double), bool(Bool), string(String)

        public init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            if let b = try? c.decode(Bool.self) { self = .bool(b) }
            else if let d = try? c.decode(Double.self) { self = .number(d) }
            else { self = .string(try c.decode(String.self)) }
        }
    }

    public func command() throws -> Command {
        func number() throws -> Double {
            guard case .number(let d)? = value, (0...1).contains(d) else { throw ControlError("\(action) needs a number from 0 to 1") }
            return d
        }
        func flag() throws -> Bool {
            guard case .bool(let b)? = value else { throw ControlError("\(action) needs true or false") }
            return b
        }
        switch action {
        case "volume": return .volume(try number())
        case "brightness": return .brightness(try number())
        case "keyboardBrightness": return .keyboardBrightness(try number())
        case "mute": return .mute(try flag())
        case "nightShift": return .nightShift(try flag())
        case "darkMode": return .darkMode(try flag())
        case "bluetooth": return .bluetooth(try flag())
        case "lowPowerMode": return .lowPowerMode(try flag())
        case "keepAwake": return .keepAwake(try flag())
        case "wifiOffFor":
            guard case .number(let m)? = value, m >= 1, m <= 240 else { throw ControlError("wifiOffFor needs 1 to 240 minutes") }
            return .wifiOffFor(minutes: Int(m))
        case "wifiOn": return .wifiOn
        case "lock": return .lock
        case "displayOff": return .displayOff(try flag())
        case "screenSaver": return .screenSaver(try flag())
        case "sleep": return .sleep
        case "media":
            guard case .string(let s)? = value, let m = MediaCommand(rawValue: s) else { throw ControlError("unknown media command") }
            return .media(m)
        case "message":
            guard case .string(let s)? = value else { throw ControlError("message needs text") }
            let text = s.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, text.count <= 280 else { throw ControlError("message needs 1 to 280 characters") }
            return .message(text)
        case "hideMessage": return .hideMessage
        case "output", "input":
            guard case .string(let id)? = value, !id.isEmpty, id.count <= 200 else { throw ControlError("\(action) needs a device id") }
            return action == "output" ? .output(id) : .input(id)
        case "holdMessage": return .holdMessage(try flag())
        case "dismissNotifications": return .dismissNotifications
        default: throw ControlError("unknown action \(action)")
        }
    }
}
