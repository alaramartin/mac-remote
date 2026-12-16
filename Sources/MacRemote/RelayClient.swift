import AppKit
import MacControls

/// Keeps one WebSocket open to the relay, runs the commands it sends, and reports state changes.
@MainActor
final class RelayClient: NSObject, URLSessionWebSocketDelegate {
    enum Status: Equatable { case notSetUp, connecting, connected, disconnected(String) }

    var onStatus: ((Status) -> Void)?
    var onCommand: ((String, Bool) -> Void)?   // description, succeeded
    var onApplied: ((Command) -> Void)?        // each command that ran
    private(set) var status: Status = .connecting { didSet { onStatus?(status) } }

    private var task: URLSessionWebSocketTask?
    private var session: URLSession!
    private var lastSent: MacState?
    private var lastMessageShowing = false
    private var stateTimer: Timer?
    private var pingTimer: Timer?
    private var retry = 0
    private var asleep = false

    override init() {
        super.init()
        session = URLSession(configuration: .default, delegate: self, delegateQueue: .main)
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.willSleep() }
        }
        ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.didWake() }
        }
    }

    func start() {
        guard let base = RelayConfig.url(), let token = RelayConfig.token() else { status = .notSetUp; return }
        var comps = URLComponents(url: base, resolvingAgainstBaseURL: false)!
        comps.scheme = comps.scheme == "http" ? "ws" : "wss"
        comps.path = "/api/mac"
        var req = URLRequest(url: comps.url!)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        status = .connecting
        task?.cancel(with: .goingAway, reason: nil)
        let t = session.webSocketTask(with: req)
        task = t
        t.resume()
        receive(on: t)
    }

    // MARK: URLSessionWebSocketDelegate

    nonisolated func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask, didOpenWithProtocol protocol: String?) {
        MainActor.assumeIsolated {
            guard webSocketTask === task else { return }
            retry = 0
            status = .connected
            lastSent = nil
            pushState()
            stateTimer?.invalidate()
            stateTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.pushState() }
            }
            pingTimer?.invalidate()
            pingTimer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.sendText(#"{"type":"ping"}"#) }
            }
        }
    }

    nonisolated func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask,
                                didCloseWith closeCode: URLSessionWebSocketTask.CloseCode, reason: Data?) {
        MainActor.assumeIsolated {
            guard webSocketTask === task else { return }
            dropped("closed (\(closeCode.rawValue))")
        }
    }

    // MARK: Messages

    private func receive(on t: URLSessionWebSocketTask) {
        t.receive { [weak self] result in
            DispatchQueue.main.async {
                guard let self, t === self.task else { return }
                switch result {
                case .failure(let error):
                    self.dropped(error.localizedDescription)
                case .success(let message):
                    if case .string(let text) = message { self.handle(text) }
                    self.receive(on: t)
                }
            }
        }
    }

    private struct Incoming: Decodable {
        let type: String
        let id: String?
        let command: WireCommand?
    }

    private func handle(_ text: String) {
        guard let msg = try? JSONDecoder().decode(Incoming.self, from: Data(text.utf8)),
              msg.type == "command", let id = msg.id, let wire = msg.command else { return }
        var reply: [String: Any] = ["type": "result", "id": id]
        do {
            let command = try wire.command()
            try command.apply()
            reply["ok"] = true
            onCommand?(wire.action, true)
            onApplied?(command)
        } catch {
            reply["ok"] = false
            reply["error"] = "\(error)"
            onCommand?("\(wire.action): \(error)", false)
        }
        send(json: reply)
        // Report the change right away rather than on the next tick.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in self?.pushState() }
    }

    private func pushState() {
        guard status == .connected else { return }
        let s = MacState.read()
        let messageShowing = MessageOverlay.shared.showing
        guard s != lastSent || messageShowing != lastMessageShowing else { return }
        lastSent = s
        lastMessageShowing = messageShowing
        guard let data = try? JSONEncoder().encode(s),
              var obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        obj["messageShowing"] = messageShowing
        send(json: ["type": "state", "state": obj])
    }

    private func send(json: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: json),
              let text = String(data: data, encoding: .utf8) else { return }
        sendText(text)
    }

    private func sendText(_ text: String) {
        task?.send(.string(text)) { _ in }
    }

    // MARK: Reconnecting, sleep

    private func dropped(_ why: String) {
        stateTimer?.invalidate()
        pingTimer?.invalidate()
        task = nil
        guard !asleep else { return }
        status = .disconnected(why)
        let delay = min(pow(2, Double(retry)), 30)
        retry += 1
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.task == nil, !self.asleep else { return }
            self.start()
        }
    }

    private func willSleep() {
        asleep = true
        sendText(#"{"type":"sleeping"}"#)
        stateTimer?.invalidate()
        pingTimer?.invalidate()
    }

    private func didWake() {
        asleep = false
        retry = 0
        // The network takes a moment to come back after waking.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.start() }
    }
}
