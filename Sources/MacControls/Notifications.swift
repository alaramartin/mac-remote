import AppKit
import ApplicationServices

/// Hides notification banners and alerts on screen. Each one is dragged off to the right,
/// as with the mouse, which keeps it in Notification Center. Its Close action would delete it,
/// so that is only used for one that won't move.
public enum Notifications {
    static let bundleID = "com.apple.notificationcenterui"

    /// Hides every notification on screen and returns how many it hid.
    /// Needs Accessibility permission; the first refusal opens the system prompt for it.
    @discardableResult
    public static func dismiss() throws -> Int {
        guard AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) else {
            throw ControlError("Mac Remote needs Accessibility access: System Settings, Privacy & Security, Accessibility")
        }
        guard let app = application() else { return 0 }
        let pointer = CGEvent(source: nil)?.location
        defer { if let pointer { CGWarpMouseCursorPosition(pointer) } }

        var hidden = 0
        var tried = Set<String>()
        // Banners queue up: hiding one can bring in the next, so look again after each.
        for _ in 0..<8 {
            guard let (element, frame) = notifications(in: app).first else { break }
            // Each notification has its own identifier, so the next banner in the same spot isn't mistaken for this one.
            let id = string(element, "AXIdentifier") ?? string(element, "AXDescription") ?? ""
            if tried.contains(id) {
                // Still there after a drag: close it instead.
                if let action = closeAction(element) { AXUIElementPerformAction(element, action as CFString) }
            } else {
                tried.insert(id)
                drag(frame)
            }
            hidden += 1
            usleep(250_000)
        }
        return hidden
    }

    /// Presses on the banner and drags it 300 points right, then lets go.
    static func drag(_ frame: CGRect) {
        let start = CGPoint(x: frame.midX, y: frame.midY)
        func post(_ type: CGEventType, _ x: CGFloat) {
            CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: CGPoint(x: x, y: start.y), mouseButton: .left)?
                .post(tap: .cghidEventTap)
            usleep(10_000)
        }
        post(.leftMouseDown, start.x)
        for step in 1...20 { post(.leftMouseDragged, start.x + CGFloat(step * 15)) }
        post(.leftMouseUp, start.x + 300)
    }

    static func application() -> AXUIElement? {
        guard let pid = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.processIdentifier
        else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        return app
    }

    /// Each notification or stack on screen, with its frame in screen coordinates.
    static func notifications(in app: AXUIElement) -> [(AXUIElement, CGRect)] {
        var found: [(AXUIElement, CGRect)] = []
        for window in children(app, "AXWindows") {
            visit(window) { element in
                guard (string(element, "AXSubrole"))?.hasPrefix("AXNotificationCenter") == true,
                      closeAction(element) != nil else { return false }
                found.append((element, frame(element)))
                return true   // a stack's children go with it
            }
        }
        return found
    }

    static func frame(_ e: AXUIElement) -> CGRect {
        var origin = CGPoint.zero, size = CGSize.zero
        var value: AnyObject?
        if AXUIElementCopyAttributeValue(e, "AXPosition" as CFString, &value) == .success, let v = value {
            AXValueGetValue(v as! AXValue, .cgPoint, &origin)
        }
        if AXUIElementCopyAttributeValue(e, "AXSize" as CFString, &value) == .success, let v = value {
            AXValueGetValue(v as! AXValue, .cgSize, &size)
        }
        return CGRect(origin: origin, size: size)
    }

    /// The app name of each notification on screen, newest first. Empty without Accessibility access.
    public static func onScreen() -> [String] {
        guard AXIsProcessTrusted(), let app = application() else { return [] }
        // The description reads "App, Title, Body".
        return notifications(in: app).map { string($0.0, "AXDescription")?.components(separatedBy: ", ").first ?? "" }
    }

    /// "Clear All" on a stack, "Close" on a single notification. Custom action names look like
    /// "Name:Close\nTarget:0x0\nSelector:(null)".
    static func closeAction(_ e: AXUIElement) -> String? {
        var names: CFArray?
        AXUIElementCopyActionNames(e, &names)
        let all = names as? [String] ?? []
        return all.first { $0.hasPrefix("Name:Clear All\n") } ?? all.first { $0.hasPrefix("Name:Close\n") }
    }

    /// Depth-first walk; `handled` returning true skips that element's children.
    static func visit(_ e: AXUIElement, _ handled: (AXUIElement) -> Bool) {
        if handled(e) { return }
        for child in children(e, "AXChildren") { visit(child, handled) }
    }

    static func children(_ e: AXUIElement, _ attribute: String) -> [AXUIElement] {
        var value: AnyObject?
        AXUIElementCopyAttributeValue(e, attribute as CFString, &value)
        return value as? [AXUIElement] ?? []
    }

    static func string(_ e: AXUIElement, _ attribute: String) -> String? {
        var value: AnyObject?
        AXUIElementCopyAttributeValue(e, attribute as CFString, &value)
        return value as? String
    }
}
