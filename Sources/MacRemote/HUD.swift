import AppKit
import SwiftUI
import MacControls

/// What the overlay shows for one change made from the phone.
struct HUDContent: Equatable {
    enum Icon: Equatable { case symbol(String), bluetooth }
    var icon: Icon
    var title: String
    var level: Double? = nil      // 0...1, drawn as a bar with the number
    var state: String? = nil      // "on", "off" and the like, when there's no level
    var lit = true                // state text in coral when something is on

    /// The overlay for a command that just ran, or nil when the screen can't show it
    /// (lock, sleep, and turning the screen off or the screen saver on).
    static func after(_ command: Command) -> HUDContent? {
        func onOff(_ icon: Icon, _ title: String, _ on: Bool) -> HUDContent {
            HUDContent(icon: icon, title: title, state: on ? "on" : "off", lit: on)
        }
        switch command {
        case .volume, .mute:
            let muted = ((try? Audio.muted()) ?? nil) ?? false
            let volume = ((try? Audio.volume()) ?? nil) ?? 0
            if muted { return HUDContent(icon: .symbol("speaker.slash"), title: "volume", state: "muted", lit: false) }
            return HUDContent(icon: .symbol(volume < 0.34 ? "speaker.wave.1" : volume < 0.67 ? "speaker.wave.2" : "speaker.wave.3"),
                              title: "volume", level: volume)
        case .brightness:
            return HUDContent(icon: .symbol("sun.max"), title: "brightness", level: (try? Display.brightness()) ?? 0)
        case .keyboardBrightness:
            return HUDContent(icon: .symbol("keyboard"), title: "keyboard", level: (try? Display.keyboardBrightness()) ?? 0)
        case .nightShift(let on): return onOff(.symbol("sunset"), "Night Shift", on)
        case .darkMode(let on): return onOff(.symbol("circle.lefthalf.filled"), "dark mode", on)
        case .bluetooth(let on): return onOff(.bluetooth, "Bluetooth", on)
        case .lowPowerMode(let on): return onOff(.symbol("battery.25"), "Low Power", on)
        case .keepAwake(let on): return onOff(.symbol("eye"), "keep awake", on)
        case .wifiOn: return onOff(.symbol("wifi"), "Wi-Fi", true)
        case .wifiOffFor(let minutes):
            return HUDContent(icon: .symbol("wifi.slash"), title: "Wi-Fi", state: "off for \(minutes) min", lit: false)
        case .media(let m):
            switch m {
            case .next: return HUDContent(icon: .symbol("forward"), title: "next")
            case .previous: return HUDContent(icon: .symbol("backward"), title: "back")
            case .play, .pause, .toggle: return HUDContent(icon: .symbol("playpause"), title: "play / pause")
            }
        case .screenSaver(false), .displayOff(false):
            return HUDContent(icon: .symbol("display"), title: "screen on")
        case .screenSaver(true), .displayOff(true), .lock, .sleep:
            return nil
        }
    }
}

// MARK: Colors (relay/DESIGN.md)

private extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: opacity)
    }
    static let ground = Color(hex: 0x170F0F)
    static let track = Color(hex: 0x2B1C1B)
    static let ink = Color(hex: 0xEDE3DD)
    static let inkMid = Color(hex: 0xD6C4BE)
    static let inkSoft = Color(hex: 0x9C8580)
    static let coral = Color(hex: 0xEE8A6C)
}

// MARK: Views

/// The screen saver's ribbed glass: a peach-to-maroon sweep with fine light and dark ribs every 7 points.
struct Ribbed: View {
    var body: some View {
        Canvas { ctx, size in
            let sweep = Gradient(stops: [
                .init(color: Color(hex: 0xEFB194), location: 0),
                .init(color: Color(hex: 0xE27A5C), location: 0.45),
                .init(color: Color(hex: 0xB8402F), location: 0.8),
                .init(color: Color(hex: 0x8E2427), location: 1),
            ])
            ctx.fill(Path(CGRect(origin: .zero, size: size)),
                     with: .linearGradient(sweep, startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0)))
            var x: CGFloat = 0
            while x < size.width {
                ctx.fill(Path(CGRect(x: x, y: 0, width: 1, height: size.height)), with: .color(Color(hex: 0xFFECE2, opacity: 0.22)))
                ctx.fill(Path(CGRect(x: x + 4, y: 0, width: 1, height: size.height)), with: .color(Color(hex: 0x5A0F14, opacity: 0.28)))
                x += 7
            }
        }
    }
}

/// The Bluetooth rune, drawn the same way as on the phone page (SF Symbols has none).
struct BluetoothRune: Shape {
    func path(in r: CGRect) -> Path {
        let s = min(r.width, r.height) / 24
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + x * s, y: r.minY + y * s) }
        var path = Path()
        path.move(to: p(7, 7)); path.addLine(to: p(17, 17)); path.addLine(to: p(12, 22))
        path.addLine(to: p(12, 2)); path.addLine(to: p(17, 7)); path.addLine(to: p(7, 17))
        return path
    }
}

struct HUDView: View {
    let content: HUDContent

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 9) {
                icon.frame(width: 22, height: 20).foregroundStyle(Color.coral)
                Text(content.title).font(.system(size: 14, weight: .medium)).foregroundStyle(Color.inkMid)
                Spacer(minLength: 12)
                if let level = content.level {
                    Text("\(Int((level * 100).rounded()))")
                        .font(.system(size: 24, weight: .semibold)).monospacedDigit().foregroundStyle(Color.ink)
                } else if let state = content.state {
                    Text(state).font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(content.lit ? Color.coral : Color.inkSoft)
                }
            }
            .frame(minHeight: 28)
            if let level = content.level {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.track)
                        Ribbed().frame(width: g.size.width * min(1, max(0, level))).clipShape(Capsule())
                    }
                }
                .frame(height: 12)
                .animation(.easeOut(duration: 0.12), value: level)
            }
        }
        .padding(.init(top: 14, leading: 16, bottom: content.level == nil ? 14 : 16, trailing: 16))
        .frame(width: 300)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.ground))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.07), lineWidth: 0.5))
    }

    @ViewBuilder private var icon: some View {
        switch content.icon {
        case .symbol(let name): Image(systemName: name).font(.system(size: 17, weight: .medium))
        case .bluetooth: BluetoothRune().stroke(style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
        }
    }
}

// MARK: Panel

/// A click-through card in the top-right corner of the screen with the menu bar, over every Space and full-screen app.
@MainActor
final class HUD {
    static let shared = HUD()

    private let host = NSHostingView(rootView: HUDView(content: HUDContent(icon: .symbol("sun.max"), title: "")))
    private lazy var panel: NSPanel = {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.ignoresMouseEvents = true
        p.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.overlayWindow)))
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        p.contentView = host
        return p
    }()
    private var hideTimer: Timer?
    private var showing = false

    func show(_ content: HUDContent) {
        host.rootView = HUDView(content: content)
        let size = host.fittingSize
        guard let screen = NSScreen.screens.first else { return }
        let area = screen.visibleFrame
        panel.setFrame(NSRect(x: area.maxX - size.width - 16, y: area.maxY - size.height - 12,
                              width: size.width, height: size.height), display: true)

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if !showing {
            showing = true
            panel.alphaValue = reduceMotion ? 1 : 0
            panel.orderFrontRegardless()
            // Start the fade on the next pass so the window is on screen, transparent, before it begins.
            DispatchQueue.main.async { [weak self] in self?.fade(to: 1, duration: reduceMotion ? 0 : 0.15, curve: .easeOut) }
        } else {
            fade(to: 1, duration: reduceMotion ? 0 : 0.15, curve: .easeOut)
        }

        hideTimer?.invalidate()
        hideTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.hide() }
        }
    }

    private func hide() {
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        fade(to: 0, duration: reduceMotion ? 0 : 0.35) { [weak self] in
            guard let self, self.panel.alphaValue == 0 else { return }
            self.panel.orderOut(nil)
            self.showing = false
        }
    }

    private func fade(to alpha: CGFloat, duration: TimeInterval, curve: CAMediaTimingFunctionName = .easeInEaseOut,
                      then done: (@MainActor () -> Void)? = nil) {
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = duration
            ctx.timingFunction = CAMediaTimingFunction(name: curve)
            panel.animator().alphaValue = alpha
        }, completionHandler: { MainActor.assumeIsolated { done?() } })
    }
}
