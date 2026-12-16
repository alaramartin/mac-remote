import AppKit
import MacControls
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    let relay = RelayClient()
    let statusLine = NSMenuItem(title: "Connecting…", action: nil, keyEquivalent: "")
    let lastLine = NSMenuItem(title: "No commands yet", action: nil, keyEquivalent: "")
    let loginItem = NSMenuItem(title: "Open at Login", action: #selector(toggleLogin), keyEquivalent: "")

    func applicationDidFinishLaunching(_ note: Notification) {
        let menu = NSMenu()
        statusLine.isEnabled = false
        lastLine.isEnabled = false
        menu.addItem(statusLine)
        menu.addItem(lastLine)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Open Remote in Browser", action: #selector(openRemote), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Reconnect", action: #selector(reconnect), keyEquivalent: "r"))
        loginItem.target = self
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(loginItem)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Mac Remote", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        item.menu = menu

        relay.onStatus = { [weak self] s in self?.show(s) }
        relay.onCommand = { [weak self] text, ok in
            let time = Date().formatted(date: .omitted, time: .shortened)
            self?.lastLine.title = ok ? "\(time): \(text)" : "\(time): failed, \(text)"
        }
        relay.onApplied = { command in
            switch command {
            case .message(let text): MessageOverlay.shared.show(text)
            case .hideMessage: MessageOverlay.shared.hide()
            case .holdMessage(let on): MessageOverlay.shared.hold(on)
            default: if let content = HUDContent.after(command) { HUD.shared.show(content) }
            }
        }
        MessageOverlay.shared.onChange = { [weak self] in self?.relay.pushState() }
        show(relay.status)
        relay.start()
    }

    func show(_ s: RelayClient.Status) {
        let (title, symbol): (String, String) = switch s {
        case .notSetUp: ("Not set up: run `mr pair <url>`", "iphone.slash")
        case .connecting: ("Connecting…", "iphone")
        case .connected: ("Connected", "iphone.radiowaves.left.and.right")
        case .disconnected(let why): ("Disconnected: \(why)", "iphone.slash")
        }
        statusLine.title = title
        NSLog("Mac Remote: %@", title)
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Mac Remote, \(title)")
        image?.isTemplate = true
        item.button?.image = image
    }

    @objc func openRemote() {
        if let url = RelayConfig.url() { NSWorkspace.shared.open(url) }
    }

    @objc func reconnect() { relay.start() }

    @objc func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch {
            lastLine.title = "Open at Login failed: \(error.localizedDescription)"
        }
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}
