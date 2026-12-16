import Foundation
import MacControls

// Test tool: `mr` prints the state as JSON, `mr <control> <value>` sets one control.
let usage = """
usage: mr                         print state as JSON
       mr volume 0.4 | mute on|off | brightness 0.7 | keyboard 0.5
       mr nightshift on|off | dark on|off | bluetooth on|off | lowpower on|off
       mr wifi-off <minutes> | wifi-on | lock | sleep
       mr screen-off on|off | screensaver on|off
       mr media play|pause|toggle|next|previous
       mr dismiss                     move the notifications on screen into Notification Center
       mr output <id> | input <id>   ids from "outputs" and "inputs" in the state
       mr pair <relay url>            store the relay URL, and read the Mac token from stdin
"""

func flag(_ s: String) -> Bool? { ["on": true, "off": false][s] }

let args = Array(CommandLine.arguments.dropFirst())
let enc = JSONEncoder()
enc.outputFormatting = [.prettyPrinted, .sortedKeys]

if args.isEmpty {
    print(String(data: try enc.encode(MacState.read()), encoding: .utf8)!)
    exit(0)
}

if args[0] == "pair", args.count == 2, let url = URL(string: args[1]) {
    guard let token = readLine()?.trimmingCharacters(in: .whitespaces), !token.isEmpty else { print("no token on stdin"); exit(2) }
    do { try RelayConfig.save(url: url, token: token); print("saved") } catch { print("error: \(error)"); exit(1) }
    exit(0)
}

let value = args.count > 1 ? args[1] : ""
let cmd: Command? = switch args[0] {
case "volume": Double(value).map { .volume($0) }
case "mute": flag(value).map { .mute($0) }
case "brightness": Double(value).map { .brightness($0) }
case "keyboard": Double(value).map { .keyboardBrightness($0) }
case "nightshift": flag(value).map { .nightShift($0) }
case "dark": flag(value).map { .darkMode($0) }
case "bluetooth": flag(value).map { .bluetooth($0) }
case "lowpower": flag(value).map { .lowPowerMode($0) }
case "wifi-off": Int(value).map { .wifiOffFor(minutes: $0) }
case "wifi-on": .wifiOn
case "lock": .lock
case "screen-off": flag(value).map { .displayOff($0) }
case "screensaver": flag(value).map { .screenSaver($0) }
case "sleep": .sleep
case "dismiss": .dismissNotifications
case "output": value.isEmpty ? nil : .output(value)
case "input": value.isEmpty ? nil : .input(value)
case "media": MediaCommand(rawValue: value).map { .media($0) }
default: nil
}

guard let cmd else { print(usage); exit(2) }
do {
    try cmd.apply()
    print("ok")
} catch {
    print("error: \(error)")
    exit(1)
}
