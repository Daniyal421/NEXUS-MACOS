import Foundation
import Network

/// How the app talks to the NEXUS daemon. On the Mac it's the daemon's private Unix socket
/// (same user only, never TCP); other transports can plug in here.
public protocol NexusTransport: AnyObject {
    var onMessage: ((JSON) -> Void)? { get set }
    var onConnected: ((Bool) -> Void)? { get set }
    func start()
    func send(_ message: JSON)
    func stop()
}

/// The daemon's socket: `$XDG_RUNTIME_DIR/nexus/shell.sock`, or `/tmp/nexus-<uid>/shell.sock` (macOS has
/// no XDG_RUNTIME_DIR). Newline-delimited JSON both ways. Reconnects by itself while the daemon starts.
public final class UnixSocketTransport: NexusTransport {
    public var onMessage: ((JSON) -> Void)?
    public var onConnected: ((Bool) -> Void)?

    private let path: String
    private let queue = DispatchQueue(label: "nexus.socket")
    private var connection: NWConnection?
    private var lines = LineBuffer()
    private var stopped = false
    private var retry: DispatchWorkItem?

    public init(path: String = UnixSocketTransport.defaultPath) {
        self.path = path
    }

    public static var defaultPath: String {
        if let xdg = ProcessInfo.processInfo.environment["XDG_RUNTIME_DIR"], !xdg.isEmpty,
           FileManager.default.fileExists(atPath: xdg) {
            return "\(xdg)/nexus/shell.sock"
        }
        return "/tmp/nexus-\(getuid())/shell.sock"
    }

    public func start() {
        queue.async { self.stopped = false; self.connect() }
    }

    public func stop() {
        queue.async {
            self.stopped = true
            self.retry?.cancel()
            self.connection?.cancel()
            self.connection = nil
        }
    }

    public func send(_ message: JSON) {
        var data = message.encoded()
        data.append(0x0A)
        queue.async { self.connection?.send(content: data, completion: .contentProcessed { _ in }) }
    }

    private func connect() {
        guard !stopped else { return }
        lines = LineBuffer()
        let conn = NWConnection(to: .unix(path: path), using: .tcp)
        connection = conn
        conn.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                self.deliverConnected(true)
                self.send(["cmd": "hello"])
                self.receive(on: conn)
            case .failed, .cancelled:
                self.deliverConnected(false)
                self.scheduleRetry()
            case .waiting:
                conn.cancel()  // the socket isn't there yet (daemon starting): try again shortly
            default:
                break
            }
        }
        conn.start(queue: queue)
    }

    private func receive(on conn: NWConnection) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 256 * 1024) { [weak self] data, _, done, error in
            guard let self else { return }
            if let data, !data.isEmpty {
                for line in self.lines.append(data) {
                    if let msg = JSON.parse(line) { DispatchQueue.main.async { self.onMessage?(msg) } }
                }
            }
            if done || error != nil {
                conn.cancel()
                return
            }
            self.receive(on: conn)
        }
    }

    private func scheduleRetry() {
        guard !stopped else { return }
        retry?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.connect() }
        retry = item
        queue.asyncAfter(deadline: .now() + 1.5, execute: item)
    }

    private func deliverConnected(_ value: Bool) {
        DispatchQueue.main.async { self.onConnected?(value) }
    }
}
