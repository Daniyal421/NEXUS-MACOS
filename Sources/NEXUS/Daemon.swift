import Foundation
import Observation

/// Starts the NEXUS daemon (`nexus --no-shell`) when it isn't already running, and stops it on quit
/// if this app started it. The daemon is a child of the app, so the permissions you grant NEXUS.app
/// (microphone, Accessibility, Screen Recording, Automation) cover what the daemon does.
@MainActor
@Observable
final class DaemonController {
    private(set) var status = "starting"      // starting | running | missing | stopped | crashed
    private(set) var executable: String?
    private var process: Process?

    static let candidates: [String] = {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var list: [String] = []
        if let custom = ProcessInfo.processInfo.environment["NEXUS_BIN"] { list.append(custom) }
        list += [
            "\(home)/Library/NEXUS/core/.venv/bin/nexus",  // where install.sh puts it
            "\(home)/NEXUS/.venv/bin/nexus",
            "\(home)/.local/bin/nexus",
        ]
        return list
    }()

    static var logURL: URL {
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/NEXUS", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("daemon.log")
    }

    func start() {
        if FileManager.default.fileExists(atPath: socketPath), socketAnswers() {
            status = "running"  // already running (started from a terminal, or a previous app session)
            return
        }
        guard let exe = Self.candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            status = "missing"
            return
        }
        executable = exe
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = ["--no-shell"]
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:" + (env["PATH"] ?? "")
        env["NEXUS_FRONTEND"] = "macos-app"
        p.environment = env
        let logURL = Self.logURL
        if !FileManager.default.fileExists(atPath: logURL.path) {
            FileManager.default.createFile(atPath: logURL.path, contents: nil)
        }
        if let log = try? FileHandle(forWritingTo: logURL) {
            log.seekToEndOfFile()
            p.standardOutput = log
            p.standardError = log
        }
        p.terminationHandler = { [weak self] proc in
            Task { @MainActor in
                guard let self else { return }
                let clean = proc.terminationStatus == 0 || (proc.terminationReason == .uncaughtSignal && proc.terminationStatus == SIGTERM)
                self.status = clean ? "stopped" : "crashed"
                self.process = nil
            }
        }
        do {
            try p.run()
            process = p
            status = "running"
        } catch {
            status = "crashed"
        }
    }

    func restart() {
        stop()
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            self.start()
        }
    }

    /// Stops the daemon only if this app started it.
    func stop() {
        guard let p = process, p.isRunning else { return }
        p.terminate()  // SIGTERM: NEXUS shuts down cleanly (saves state, unloads audio devices)
        process = nil
        status = "stopped"
    }

    private var socketPath: String {
        if let xdg = ProcessInfo.processInfo.environment["XDG_RUNTIME_DIR"], !xdg.isEmpty { return "\(xdg)/nexus/shell.sock" }
        return "/tmp/nexus-\(getuid())/shell.sock"
    }

    /// Whether something is listening on the socket (a stale file from a crash doesn't count).
    private func socketAnswers() -> Bool {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let path = socketPath
        guard path.utf8.count < MemoryLayout.size(ofValue: addr.sun_path) else { return false }
        withUnsafeMutablePointer(to: &addr.sun_path) { ptr in
            ptr.withMemoryRebound(to: CChar.self, capacity: path.utf8.count + 1) { _ = strcpy($0, path) }
        }
        let len = socklen_t(MemoryLayout<sockaddr_un>.size)
        return withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, len) == 0 }
        }
    }
}
