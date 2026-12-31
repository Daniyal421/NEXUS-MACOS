import AppKit
import Foundation
import Observation
import SwiftUI

/// First launch on a Mac without NEXUS: runs the installer bundled inside the app
/// (Contents/Resources/setup/scripts/install.sh --app) and follows its @@ progress lines.
/// Your answers go to the installer as environment variables; the ElevenLabs key is never
/// written to the log (the installer saves it to ~/.config/nexus/secrets, mode 600).
@MainActor
@Observable
final class SetupController {
    enum Phase: Equatable { case options, running, needsHomebrew, failed(String), done }

    struct Step: Identifiable {
        let id = UUID()
        let title: String
        var state = "running"          // running | done | warn
        var detail = ""
    }

    var phase: Phase = .options
    var steps: [Step] = []
    var warnings: [String] = []
    var lastLine = ""

    // answers
    var city = ""
    var wantCute = true
    var elevenLabsKey = ""
    var normalVoice = "onwK4e9ZLuTAKqWW03F9"   // Daniel, a stock ElevenLabs voice
    var cuteVoice = ""
    var wantPhonon = true
    var wantExtraModels = false
    var ollamaAtLogin = true

    private var process: Process?
    static let expected = ["Homebrew packages", "NEXUS itself", "Speech recognition and voices",
                           "Language models", "Settings", "Phonon speech recognition"]

    static var logURL: URL {
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/NEXUS", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("setup.log")
    }

    static var script: URL? {
        guard let res = Bundle.main.resourceURL else { return nil }
        let url = res.appendingPathComponent("setup/scripts/install.sh")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    static var homebrewInstalled: Bool {
        ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"].contains { FileManager.default.isExecutableFile(atPath: $0) }
    }

    var progress: Double {
        let total = Double(Self.expected.count - (wantPhonon ? 0 : 1))
        let done = Double(steps.filter { $0.state != "running" }.count)
        return min(1, done / max(1, total))
    }

    func start() {
        guard let script = Self.script else {
            phase = .failed("The installer is missing from this copy of NEXUS.app. Download it again from the Releases page.")
            return
        }
        guard Self.homebrewInstalled else { phase = .needsHomebrew; return }
        steps = []
        warnings = []
        phase = .running

        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = [script.path, "--app"]
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        env["NEXUS_CITY"] = city
        env["WANT_CUTE"] = wantCute ? "y" : "n"
        env["WANT_PHONON"] = wantPhonon ? "y" : "n"
        env["WANT_EXTRA_MODELS"] = wantExtraModels ? "y" : "n"
        env["WANT_OLLAMA_AT_LOGIN"] = ollamaAtLogin ? "y" : "n"
        env["WANT_APP"] = "n"
        let key = elevenLabsKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !key.isEmpty {
            env["ELEVENLABS_API_KEY"] = key
            env["NORMAL_VOICE_ID"] = normalVoice.trimmingCharacters(in: .whitespaces)
            env["ELEVENLABS_VOICE_ID"] = wantCute ? cuteVoice.trimmingCharacters(in: .whitespaces) : ""
        }
        p.environment = env

        let logURL = Self.logURL
        FileManager.default.createFile(atPath: logURL.path, contents: nil)
        let log = try? FileHandle(forWritingTo: logURL)
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        var buffer = Data()
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let chunk = handle.availableData
            guard !chunk.isEmpty else { return }
            log?.write(chunk)
            buffer.append(chunk)
            var lines: [String] = []
            while let nl = buffer.firstIndex(of: 0x0A) {
                lines.append(String(decoding: buffer[buffer.startIndex..<nl], as: UTF8.self))
                buffer.removeSubrange(buffer.startIndex...nl)
            }
            if lines.isEmpty { return }
            Task { @MainActor in lines.forEach { self?.handle($0) } }
        }
        p.terminationHandler = { [weak self] proc in
            pipe.fileHandleForReading.readabilityHandler = nil
            try? log?.close()
            Task { @MainActor in
                guard let self else { return }
                self.process = nil
                if self.phase == .running {
                    self.phase = proc.terminationStatus == 0 ? .done : .failed(self.lastLine.isEmpty ? "Setup stopped (exit \(proc.terminationStatus))." : self.lastLine)
                }
            }
        }
        do {
            try p.run()
            process = p
            elevenLabsKey = ""   // handed to the installer; not kept in the app
        } catch {
            phase = .failed("Couldn't start the installer: \(error.localizedDescription)")
        }
    }

    func cancel() {
        process?.terminate()
        process = nil
        phase = .options
    }

    private func finishRunning() {
        if let i = steps.indices.last, steps[i].state == "running" { steps[i].state = "done" }
    }

    private func handle(_ raw: String) {
        let line = raw.trimmingCharacters(in: .whitespaces)
        if line.hasPrefix("@@STEP ") {
            finishRunning()
            steps.append(Step(title: String(line.dropFirst(7))))
        } else if line.hasPrefix("@@OK ") {
            if let i = steps.indices.last { steps[i].detail = String(line.dropFirst(5)) }
        } else if line.hasPrefix("@@WARN ") {
            let w = String(line.dropFirst(7))
            warnings.append(w)
            if let i = steps.indices.last { steps[i].state = "warn"; steps[i].detail = w }
        } else if line.hasPrefix("@@FAIL ") {
            phase = .failed(String(line.dropFirst(7)))
        } else if line == "@@NEEDBREW" {
            phase = .needsHomebrew
        } else if line == "@@DONE" {
            finishRunning()
            phase = .done
        } else if !line.isEmpty && !line.hasPrefix("@@") {
            lastLine = String(line.prefix(140))
        }
    }
}

struct SetupView: View {
    @Environment(SetupController.self) private var setup
    @Environment(DaemonController.self) private var daemon
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                Orb(state: setup.phase == .running ? "thinking" : "idle", size: 46)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 22, weight: .heavy, design: .rounded))
                    Text(subtitle).foregroundStyle(.secondary).font(.callout)
                }
            }
            switch setup.phase {
            case .options: OptionsForm()
            case .running: ProgressList()
            case .needsHomebrew: HomebrewHelp()
            case .failed(let why): FailedView(why: why)
            case .done: DoneView { finish() }
            }
        }
        .padding(28)
        .frame(width: 540)
        .background(Theme.backdrop)
        .preferredColorScheme(.dark)
    }

    private var title: String {
        switch setup.phase {
        case .done: return "NEXUS is ready"
        case .running: return "Setting up NEXUS"
        default: return "Set up NEXUS"
        }
    }
    private var subtitle: String {
        switch setup.phase {
        case .running: return "About 10 GB to download. You can keep using your Mac."
        case .done: return "Everything runs on this Mac."
        default: return "One-time setup: local models, voices and speech recognition."
        }
    }

    private func finish() {
        daemon.start()
        dismissWindow(id: "setup")
        if UserDefaults.standard.bool(forKey: "welcomeDone") { WindowOpener.show("main") } else { WindowOpener.show("welcome") }
    }
}

private struct OptionsForm: View {
    @Environment(SetupController.self) private var setup

    var body: some View {
        @Bindable var s = setup
        VStack(alignment: .leading, spacing: 12) {
            SetupCard {
                Toggle("Cute mode as well as the normal butler", isOn: $s.wantCute)
                Toggle("Phonon 2.5 speech recognition (offline, Apple GPU)", isOn: $s.wantPhonon)
                Toggle("Start the model server when I log in", isOn: $s.ollamaAtLogin)
                Toggle("Extra language models (about 7 GB more)", isOn: $s.wantExtraModels)
            }
            SetupCard {
                TextField("Your city, for weather (optional)", text: $s.city).textFieldStyle(.roundedBorder)
            }
            SetupCard {
                Text("ElevenLabs voices (optional)").font(.system(size: 12, weight: .semibold, design: .rounded))
                SecureField("API key: leave empty for the local voices", text: $s.elevenLabsKey).textFieldStyle(.roundedBorder)
                if !setup.elevenLabsKey.isEmpty {
                    TextField("Voice ID for normal mode", text: $s.normalVoice).textFieldStyle(.roundedBorder)
                    if setup.wantCute {
                        TextField("Voice ID for cute mode (optional)", text: $s.cuteVoice).textFieldStyle(.roundedBorder)
                    }
                }
                Text("The key is saved only on this Mac, in ~/.config/nexus/secrets (readable by you alone).")
                    .font(.system(size: 10)).foregroundStyle(.tertiary)
            }
            Text("Setup installs a few Homebrew packages (git, Python, uv, Ollama, ffmpeg…), puts NEXUS in ~/Library/NEXUS and its settings in ~/.config/nexus. Nothing else on your Mac changes.")
                .font(.system(size: 11)).foregroundStyle(.secondary)
            HStack {
                Spacer()
                PillButton(title: "Install", symbol: "arrow.down.circle.fill", prominent: true) { setup.start() }
            }
        }
        .toggleStyle(.switch)
        .font(.system(size: 12, design: .rounded))
    }
}

private struct ProgressList: View {
    @Environment(SetupController.self) private var setup

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ProgressView(value: setup.progress).tint(Theme.pink)
            SetupCard {
                ForEach(setup.steps) { step in
                    HStack(alignment: .top, spacing: 10) {
                        Group {
                            if step.state == "running" { ProgressView().controlSize(.small) }
                            else if step.state == "warn" { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.amber) }
                            else { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.green) }
                        }
                        .frame(width: 18)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(step.title).font(.system(size: 12, weight: .semibold, design: .rounded))
                            if !step.detail.isEmpty {
                                Text(step.detail).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(2)
                            }
                        }
                    }
                }
                if setup.steps.isEmpty { Text("Starting…").foregroundStyle(.secondary).font(.system(size: 12)) }
            }
            Text(setup.lastLine).font(.system(size: 10, design: .monospaced)).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.middle)
            HStack {
                Button("Show log") { NSWorkspace.shared.open(SetupController.logURL) }.buttonStyle(.plain).foregroundStyle(.secondary)
                Spacer()
                Button("Cancel") { setup.cancel() }.buttonStyle(.plain).foregroundStyle(.secondary)
            }
            .font(.system(size: 11))
        }
    }
}

private struct HomebrewHelp: View {
    @Environment(SetupController.self) private var setup
    static let command = "/bin/bash -c \"$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)\""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("NEXUS uses Homebrew, the standard package manager for macOS, to install its tools. Installing Homebrew needs your Mac password, so it runs in Terminal:")
                .font(.system(size: 12)).foregroundStyle(.secondary)
            SetupCard {
                Text(Self.command).font(.system(size: 10, design: .monospaced)).textSelection(.enabled)
            }
            HStack(spacing: 10) {
                PillButton(title: "Copy command", symbol: "doc.on.doc") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(Self.command, forType: .string)
                }
                PillButton(title: "Open Terminal", symbol: "terminal") {
                    NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app"))
                }
                Spacer()
                PillButton(title: "I've installed it", symbol: "arrow.clockwise", prominent: true) { setup.start() }
            }
        }
    }
}

private struct FailedView: View {
    @Environment(SetupController.self) private var setup
    var why: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(why, systemImage: "xmark.octagon.fill").foregroundStyle(Theme.red).font(.system(size: 12))
            Text("Setup is safe to run again: finished parts are skipped.").font(.system(size: 11)).foregroundStyle(.secondary)
            HStack {
                Button("Show log") { NSWorkspace.shared.open(SetupController.logURL) }.buttonStyle(.plain).foregroundStyle(.secondary)
                Spacer()
                PillButton(title: "Try again", symbol: "arrow.clockwise", prominent: true) { setup.start() }
            }
        }
    }
}

private struct DoneView: View {
    @Environment(SetupController.self) private var setup
    var start: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !setup.warnings.isEmpty {
                SetupCard {
                    Text("Finished with notes").font(.system(size: 12, weight: .semibold, design: .rounded))
                    ForEach(setup.warnings, id: \.self) { Text("• " + $0).font(.system(size: 11)).foregroundStyle(.secondary) }
                }
            }
            Text("⌥Space opens NEXUS · ⌃⌥Space talks · or just say “Nexus”. It lives in the menu bar.")
                .font(.system(size: 12)).foregroundStyle(.secondary)
            HStack {
                Spacer()
                PillButton(title: "Start NEXUS", symbol: "arrow.right", prominent: true) { start() }
            }
        }
    }
}

/// A rounded glass group, as used across the app.
private struct SetupCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 8) { content }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.hairline))
    }
}
