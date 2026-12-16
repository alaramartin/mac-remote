import AppKit
import SwiftUI

/// A message typed on the phone, shown in a card in the middle of the screen.
struct MessageView: View {
    let text: String
    let shownAt: Date
    let duration: TimeInterval
    let held: Bool

    var body: some View {
        VStack(spacing: 36) {
            Text(text)
                .font(.system(size: 120, weight: .semibold))
                .foregroundStyle(Color.ink)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.12)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Time left before the card fades, drawn the way the HUD draws a level. Full while held.
            TimelineView(.animation(paused: held)) { context in
                let left = held ? 1 : max(0, 1 - context.date.timeIntervalSince(shownAt) / duration)
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.track)
                        Ribbed().frame(width: g.size.width * left).clipShape(Capsule())
                    }
                }
            }
            .frame(height: 10)
        }
        .padding(.init(top: 56, leading: 64, bottom: 44, trailing: 64))
        .background(RoundedRectangle(cornerRadius: 32, style: .continuous).fill(Color.ground))
        .overlay(RoundedRectangle(cornerRadius: 32, style: .continuous).strokeBorder(Color.white.opacity(0.07), lineWidth: 1))
    }
}

/// Takes the click that dismisses the card without first needing the app to be active.
private final class ClickHost<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// The message card: 60% of the screen, over every Space and full-screen app. It fades after a few seconds,
/// when it's clicked, or when it's hidden from the phone, and stays while the phone's hold button is down.
@MainActor
final class MessageOverlay {
    /// What the phone is told about the card, so it can show the same message while it's up.
    struct Report: Equatable {
        var text: String
        var held: Bool
        var id: Int     // changes each time the card is shown, so the phone restarts its countdown
        var json: [String: Any] { ["text": text, "held": held, "id": id] }
    }

    static let shared = MessageOverlay()
    static let duration: TimeInterval = 4
    /// How long a hold lasts without the phone renewing it, so a dropped connection can't leave the card up.
    static let holdGrace: TimeInterval = 2.5

    private(set) var showing = false
    var onChange: (() -> Void)?
    private var lastText: String?
    private var held = false
    private var shownCount = 0
    private var hideTimer: Timer?
    private var holdTimer: Timer?
    private lazy var panel: NSPanel = {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.overlayWindow)))
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        return p
    }()

    var report: Report? {
        guard showing, let text = lastText else { return nil }
        return Report(text: text, held: held, id: shownCount)
    }

    func show(_ text: String) {
        lastText = text
        held = false
        holdTimer?.invalidate()
        present(text)
        startHideTimer(Self.duration)
    }

    /// True keeps the card up (bringing back the last message if it has faded); false lets it fade now.
    func hold(_ on: Bool) {
        if on {
            guard let text = lastText else { return }
            if !held || !showing {
                held = true
                present(text)
            }
            hideTimer?.invalidate()
            holdTimer?.invalidate()
            holdTimer = Timer.scheduledTimer(withTimeInterval: Self.holdGrace, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.hold(false) }
            }
        } else if held {
            held = false
            holdTimer?.invalidate()
            hide()
        }
    }

    func hide() {
        hideTimer?.invalidate()
        holdTimer?.invalidate()
        held = false
        guard showing else { return }
        showing = false
        onChange?()
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        fade(to: 0, duration: reduceMotion ? 0 : 0.35) { [weak self] in
            guard let self, !self.showing else { return }
            self.panel.orderOut(nil)
            self.panel.contentView = nil
        }
    }

    private func present(_ text: String) {
        guard let screen = NSScreen.screens.first else { return }
        shownCount += 1
        let f = screen.frame
        let size = NSSize(width: (f.width * 0.6).rounded(), height: (f.height * 0.6).rounded())
        let view = MessageView(text: text, shownAt: Date(), duration: Self.duration, held: held)
            .onTapGesture { [weak self] in self?.hide() }
        panel.contentView = ClickHost(rootView: AnyView(view))
        panel.setFrame(NSRect(x: f.midX - size.width / 2, y: f.midY - size.height / 2,
                              width: size.width, height: size.height), display: true)

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if !showing {
            showing = true
            panel.alphaValue = reduceMotion ? 1 : 0
            panel.orderFrontRegardless()
            DispatchQueue.main.async { [weak self] in self?.fade(to: 1, duration: reduceMotion ? 0 : 0.15) }
        } else {
            fade(to: 1, duration: reduceMotion ? 0 : 0.15)
        }
        onChange?()
    }

    private func startHideTimer(_ after: TimeInterval) {
        hideTimer?.invalidate()
        hideTimer = Timer.scheduledTimer(withTimeInterval: after, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.hide() }
        }
    }

    private func fade(to alpha: CGFloat, duration: TimeInterval, then done: (@MainActor () -> Void)? = nil) {
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = duration
            ctx.timingFunction = CAMediaTimingFunction(name: alpha > 0 ? .easeOut : .easeInEaseOut)
            panel.animator().alphaValue = alpha
        }, completionHandler: { MainActor.assumeIsolated { done?() } })
    }
}
