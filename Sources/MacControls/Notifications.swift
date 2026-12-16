import AppKit
import ApplicationServices

/// Closes notification banners and alerts on screen, through the Close action that
/// Notification Center gives each one in the accessibility tree.
public enum Notifications {
    static let bundleID = "com.apple.notificationcenterui"

    /// Closes every notification on screen and returns how many it closed.
    /// Needs Accessibility permission; the first refusal opens the system prompt for it.
    @discardableResult
    public static func dismiss() throws -> Int {
        guard AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) else {
            throw ControlError("Mac Remote needs Accessibility access: System Settings, Privacy & Security, Accessibility")
        }
        guard let pid = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.processIdentifier
        else { return 0 }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 2)

        var closed = 0
        for window in children(app, "AXWindows") {
            visit(window) { element in
                guard (string(element, "AXSubrole"))?.hasPrefix("AXNotificationCenter") == true,
                      let action = closeAction(element) else { return false }
                if AXUIElementPerformAction(element, action as CFString) == .success { closed += 1 }
                return true   // a closed stack takes its children with it
            }
        }
        return closed
    }

    /// The app name of each notification on screen, newest first. Empty without Accessibility access.
    public static func onScreen() -> [String] {
        guard AXIsProcessTrusted(),
              let pid = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.processIdentifier
        else { return [] }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        var apps: [String] = []
        for window in children(app, "AXWindows") {
            visit(window) { element in
                guard (string(element, "AXSubrole"))?.hasPrefix("AXNotificationCenter") == true,
                      closeAction(element) != nil else { return false }
                // The description reads "App, Title, Body".
                let description = string(element, "AXDescription") ?? ""
                apps.append(description.components(separatedBy: ", ").first ?? "")
                return true
            }
        }
        return apps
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
