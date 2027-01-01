import Foundation
import Observation

/// Starts NEXUS (`nexus --no-shell`) and its model server (`ollama serve`) when they aren't
/// already running, and stops whichever of them this app started when you quit. Both are
/// children of the app, so the permissions you grant NEXUS.app (microphone, Accessibility, Screen
/// Recording, Automation) cover what NEXUS does. Nothing is added to your login items.
@MainActor
@Observable
final class DaemonController {
    private(set) var status = "starting"        // starting | running | missing | stopped | crashed
    private(set) var ollamaStatus = "starting"  // starting | running | missing | stopped
    private(set) var executable: String?
    private(set) var lastError = ""
    private var process: Process?
    private var ollama: Process?

    static let home = FileManager.default.homeDirectoryForCurrentUser.path

    static let candidates: [String] = {
        var list: [String] = []
        if let custom = ProcessInfo.processInfo.environment["NEXUS_BIN"] { list.append(custom) }
        list += [
            "\(home)/Library/NEXUS/core/.venv/bin/nexus",  // where setup puts it
            "\(home)/NEXUS/.venv/bin/nexus",
            "\(home)/.local/bin/nexus",
        ]
        return list
    }()

    static let ollamaCandidates = [
        "\(home)/Library/NEXUS/ollama/ollama",              // where setup puts it
        "/Applications/Ollama.app/Contents/Resources/ollama",
        "/opt/homebrew/bin/ollama",
        "/usr/local/bin/ollama",
    ]

    /// PATH for NEXUS and the tools it runs: setup's own tools first (uv, for Phonon), then the system.
    static let path = ["\(home)/Library/NEXUS/bin", "\(home)/Library/NEXUS/ollama", "\(home)/.local/bin",
                       "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"].joined(separator: ":")

    nonisolated static var logDirPath: String {
        let dir = NSHomeDirectory() + "/Library/Logs/NEXUS"
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        return dir
    }
    nonisolated static var logDir: URL { URL(fileURLWithPath: logDirPath, isDirectory: true) }
    static var logURL: URL { logDir.appendingPathComponent("daemon.log") }

    static var installedExecutable: String? {
        candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    func start() {
        startOllama()
        if socketAnswers() {
            status = "running"  // already running (started from a terminal, or a previous app session)
            return
        }
        guard let exe = Self.installedExecutable else {
            status = "missing"
            return
        }
        executable = exe
        lastError = ""
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = ["--no-shell"]
        p.environment = Self.environment()
        attachLog(p, Self.logURL)
        p.terminationHandler = { [weak self] proc in
            Task { @MainActor in
                guard let self, self.process === proc else { return }
                let clean = proc.terminationStatus == 0 || (proc.terminationReason == .uncaughtSignal && proc.terminationStatus == SIGTERM)
                self.status = clean ? "stopped" : "crashed"
                if !clean { self.lastError = Self.lastLogLine() }
                self.process = nil
            }
        }
        do {
            try p.run()
            process = p
            status = "running"
        } catch {
            status = "crashed"
            lastError = error.localizedDescription
        }
    }

    func restart() {
        stop()
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            self.start()
        }
    }

    /// Stops NEXUS, only if this app started it.
    func stop() {
        guard let p = process, p.isRunning else { return }
        process = nil
        p.terminate()  // SIGTERM: NEXUS shuts down cleanly (saves state, releases the microphone)
        status = "stopped"
    }

    /// On quit: NEXUS and the model server, whichever this app started. Each gets 3 seconds to
    /// shut down cleanly, then is stopped for certain, so nothing is left running to get in the way
    /// of the next start or an update.
    func stopAll() {
        let children = [process, ollama].compactMap { $0 }.filter(\.isRunning)
        process = nil
        ollama = nil
        children.forEach { $0.terminate() }
        let deadline = Date().addingTimeInterval(3)
        while children.contains(where: \.isRunning) && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        for p in children where p.isRunning { kill(p.processIdentifier, SIGKILL) }
    }

    // MARK: the model server

    private func startOllama() {
        if Self.portOpen(11434) { ollamaStatus = "running"; return }
        if let o = ollama, o.isRunning { return }
        guard let exe = Self.ollamaCandidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            ollamaStatus = "missing"
            return
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = ["serve"]
        var env = Self.environment()
        env["OLLAMA_HOST"] = "127.0.0.1:11434"  // this Mac only, never the network
        p.environment = env
        attachLog(p, Self.logDir.appendingPathComponent("ollama.log"))
        p.terminationHandler = { [weak self] proc in
            Task { @MainActor in
                guard let self, self.ollama === proc else { return }
                self.ollamaStatus = "stopped"
                self.ollama = nil
            }
        }
        do {
            try p.run()
            ollama = p
            ollamaStatus = "running"
        } catch {
            ollamaStatus = "stopped"
        }
    }

    // MARK: helpers

    static func environment() -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = path
        env["NEXUS_FRONTEND"] = "macos-app"
        return env
    }

    private func attachLog(_ p: Process, _ url: URL) {
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: nil)
        }
        if let log = try? FileHandle(forWritingTo: url) {
            log.seekToEndOfFile()
            p.standardOutput = log
            p.standardError = log
        }
    }

    private static func lastLogLine() -> String {
        guard let data = try? Data(contentsOf: logURL) else { return "" }
        let tail = String(decoding: data.suffix(4000), as: UTF8.self)
        return tail.split(separator: "\n").last.map { String($0.prefix(200)) } ?? ""
    }

    /// Runs `nexus <args>` (for one-off setup commands) and returns its exit status and output.
    static func runNexus(_ args: [String]) async -> (Int32, String) {
        guard let exe = installedExecutable else { return (127, "NEXUS isn't installed.") }
        let env = environment()
        return await Task.detached {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: exe)
            p.arguments = args
            p.environment = env
            let pipe = Pipe()
            p.standardOutput = pipe
            p.standardError = pipe
            p.standardInput = FileHandle.nullDevice
            do { try p.run() } catch { return (Int32(126), error.localizedDescription) }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            return (p.terminationStatus, String(decoding: data, as: UTF8.self))
        }.value
    }

    private var socketPath: String {
        if let xdg = ProcessInfo.processInfo.environment["XDG_RUNTIME_DIR"], !xdg.isEmpty { return "\(xdg)/nexus/shell.sock" }
        return "/tmp/nexus-\(getuid())/shell.sock"
    }

    /// Whether something is listening on NEXUS's socket (a stale file from a crash doesn't count).
    private func socketAnswers() -> Bool {
        let path = socketPath
        guard FileManager.default.fileExists(atPath: path) else { return false }
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        guard path.utf8.count < MemoryLayout.size(ofValue: addr.sun_path) else { return false }
        withUnsafeMutablePointer(to: &addr.sun_path) { ptr in
            ptr.withMemoryRebound(to: CChar.self, capacity: path.utf8.count + 1) { _ = strcpy($0, path) }
        }
        let len = socklen_t(MemoryLayout<sockaddr_un>.size)
        return withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, len) == 0 }
        }
    }

    /// Whether something answers on 127.0.0.1:port.
    static func portOpen(_ port: UInt16) -> Bool {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        let len = socklen_t(MemoryLayout<sockaddr_in>.size)
        return withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, len) == 0 }
        }
    }
}
