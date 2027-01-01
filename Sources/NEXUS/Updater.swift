import AppKit
import CryptoKit
import Foundation
import Observation

/// Updates NEXUS.app in place from the GitHub release, so you never replace the app by hand while
/// it's running: download the disk image, check it against the release's SHA-256, check the app
/// inside (signature, bundle ID, version), quit, swap the app, reopen it. After an app update the
/// new version also updates NEXUS itself (the Setup window's update mode).
///
/// Checking asks github.com which release is the latest (the release page's redirect): no data about you.
@MainActor
@Observable
final class Updater {
    enum State: Equatable {
        case idle, checking, upToDate, available(String), downloading, installing, failed(String)
    }

    struct Release: Equatable {
        var version: String
        var dmg: URL
        var sha256: URL
    }

    private(set) var state: State = .idle {
        didSet { if state != oldValue { Self.log("state: \(state)") } }
    }
    private(set) var release: Release?

    static let repo = "Daniyal421/NEXUS-MACOS"

    /// ~/Library/Logs/NEXUS/updater.log: every step, so a failed update can be explained.
    static var logURL: URL { DaemonController.logDir.appendingPathComponent("updater.log") }

    nonisolated static func log(_ line: String) {
        let stamp = ISO8601DateFormatter().string(from: Date())
        let data = Data("\(stamp) \(line)\n".utf8)
        let url = DaemonController.logDirPath + "/updater.log"
        if let h = FileHandle(forWritingAtPath: url) {
            h.seekToEndOfFile(); h.write(data); try? h.close()
        } else {
            FileManager.default.createFile(atPath: url, contents: data)
        }
        FileHandle.standardError.write(data)
    }
    static var currentVersion: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0" }

    var autoCheck: Bool {
        get { UserDefaults.standard.object(forKey: "autoCheckUpdates") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "autoCheckUpdates") }
    }

    var updateAvailable: Bool {
        if case .available = state { return true }
        return false
    }

    /// Once a day at most, if automatic checks are on.
    func checkIfDue() {
        guard autoCheck else { return }
        let last = UserDefaults.standard.double(forKey: "lastUpdateCheck")
        guard Date().timeIntervalSince1970 - last > 86_400 else { return }
        Task { await check() }
    }

    func check() async {
        if state == .downloading || state == .installing { return }
        state = .checking
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "lastUpdateCheck")
        do {
            // github.com/…/releases/latest redirects to …/releases/tag/vX.Y.Z. This is the ordinary
            // website, not the API, so it isn't subject to the API's limit on anonymous requests.
            var req = URLRequest(url: URL(string: "https://github.com/\(Self.repo)/releases/latest")!)
            req.httpMethod = "HEAD"
            req.timeoutInterval = 20
            let (_, resp) = try await URLSession.shared.data(for: req)
            let http = resp as? HTTPURLResponse
            Self.log("latest release: HTTP \(http?.statusCode ?? 0) \(http?.url?.absoluteString ?? ""), current \(Self.currentVersion)")
            guard http?.statusCode == 200, let final = http?.url, final.path.contains("/releases/tag/") else {
                throw UpdateError("Couldn't reach GitHub to check for updates.")
            }
            let tag = final.lastPathComponent
            let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
            guard Self.isNewer(version, than: Self.currentVersion) else {
                release = nil
                state = .upToDate
                return
            }
            let base = "https://github.com/\(Self.repo)/releases/download/\(tag)/NEXUS-\(version).dmg"
            release = Release(version: version, dmg: URL(string: base)!, sha256: URL(string: base + ".sha256")!)
            Self.log("update \(version): \(base)")
            state = .available(version)
        } catch {
            state = .failed((error as? UpdateError)?.message ?? "Couldn't check for updates: \(error.localizedDescription)")
        }
    }

    /// Downloads, checks and installs the update, then quits; a small helper swaps the app and reopens it.
    func install() async {
        guard let release else { return }
        let appURL = Bundle.main.bundleURL
        let parent = appURL.deletingLastPathComponent()
        guard FileManager.default.isWritableFile(atPath: parent.path) else {
            state = .failed("NEXUS can't replace itself in \(parent.path). Move NEXUS.app to Applications and try again.")
            return
        }
        state = .downloading
        do {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("nexus-update-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

            let (shaData, shaResp) = try await URLSession.shared.data(from: release.sha256)
            guard (shaResp as? HTTPURLResponse)?.statusCode == 200 else {
                throw UpdateError("Version \(release.version) is out, but its download isn't ready yet. Try again in a few minutes.")
            }
            let expected = String(decoding: shaData, as: UTF8.self).split(whereSeparator: { $0 == " " || $0 == "\n" }).first.map(String.init) ?? ""
            let (tmpDmg, dmgResp) = try await URLSession.shared.download(from: release.dmg)
            guard (dmgResp as? HTTPURLResponse)?.statusCode == 200 else {
                throw UpdateError("Couldn't download version \(release.version).")
            }
            let dmg = dir.appendingPathComponent("NEXUS.dmg")
            try FileManager.default.moveItem(at: tmpDmg, to: dmg)
            let digest = SHA256.hash(data: try Data(contentsOf: dmg, options: .mappedIfSafe)).map { String(format: "%02x", $0) }.joined()
            Self.log("downloaded \(dmg.path); sha256 \(digest), expected \(expected)")
            guard expected.count == 64, digest == expected.lowercased() else {
                throw UpdateError("The download didn't match its published checksum, so nothing was changed.")
            }

            state = .installing
            let mount = dir.appendingPathComponent("mnt")
            try await Self.run("/usr/bin/hdiutil", ["attach", "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", mount.path, dmg.path])
            let staged = dir.appendingPathComponent("NEXUS.app")
            do {
                try await Self.run("/usr/bin/ditto", [mount.appendingPathComponent("NEXUS.app").path, staged.path])
            } catch {
                _ = try? await Self.run("/usr/bin/hdiutil", ["detach", "-force", mount.path])
                throw error
            }
            _ = try? await Self.run("/usr/bin/hdiutil", ["detach", "-force", mount.path])

            let info = NSDictionary(contentsOf: staged.appendingPathComponent("Contents/Info.plist"))
            guard info?["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier,
                  info?["CFBundleShortVersionString"] as? String == release.version else {
                throw UpdateError("The downloaded app isn't the expected NEXUS \(release.version), so nothing was changed.")
            }
            try await Self.run("/usr/bin/codesign", ["--verify", "--strict", staged.path])
            Self.log("staged \(staged.path) checks out; swapping into \(appURL.path) after quitting")

            let helper = dir.appendingPathComponent("swap.sh")
            try Self.swapScript.write(to: helper, atomically: true, encoding: .utf8)
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/bash")
            p.arguments = [helper.path, String(getpid()), staged.path, appURL.path, dir.path]
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            try p.run()   // keeps running after NEXUS quits

            UserDefaults.standard.set(true, forKey: "updateCoreAfterAppUpdate")
            NSApp.terminate(nil)
        } catch {
            state = .failed((error as? UpdateError)?.message ?? "The update didn't install: \(error.localizedDescription)")
        }
    }

    /// Waits for NEXUS to quit (forcing it after 20 s), swaps the app (putting the old one back if
    /// anything fails), reopens it and tidies up.
    static let swapScript = """
    #!/bin/bash
    pid="$1" src="$2" dst="$3" dir="$4"
    for _ in $(seq 100); do kill -0 "$pid" 2>/dev/null || break; sleep 0.2; done
    kill -9 "$pid" 2>/dev/null
    sleep 0.5
    log() { echo "$(date -u +%FT%TZ) swap: $*" >> "$HOME/Library/Logs/NEXUS/updater.log"; }
    log "NEXUS quit; replacing $dst"
    rm -rf "$dst.old"
    if mv "$dst" "$dst.old" && /usr/bin/ditto "$src" "$dst"; then
        rm -rf "$dst.old"
        log "replaced"
    else
        rm -rf "$dst"; mv "$dst.old" "$dst"
        log "failed; put the old app back"
    fi
    /usr/bin/open "$dst" && log "reopened"
    rm -rf "$dir"
    """

    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }

    @discardableResult
    private static func run(_ exe: String, _ args: [String]) async throws -> String {
        try await Task.detached {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: exe)
            p.arguments = args
            let pipe = Pipe()
            p.standardOutput = pipe
            p.standardError = pipe
            try p.run()
            let out = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            p.waitUntilExit()
            guard p.terminationStatus == 0 else {
                throw UpdateError("\(URL(fileURLWithPath: exe).lastPathComponent) failed: \(out.suffix(200))")
            }
            return out
        }.value
    }
}

struct UpdateError: Error {
    let message: String
    init(_ message: String) { self.message = message }
}
