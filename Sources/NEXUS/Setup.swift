import AppKit
import Foundation
import Observation
import SwiftUI

/// Installs NEXUS on a Mac that doesn't have it: runs the installer bundled inside the app
/// (Contents/Resources/setup/scripts/install.sh --app) and follows its @@ progress lines.
/// No Homebrew, no Xcode, no password: everything goes in ~/Library/NEXUS and ~/.config/nexus.
/// Options go to the installer as environment variables; the ElevenLabs key is never written to
/// the log (the installer saves it to ~/.config/nexus/secrets, mode 600).
@MainActor
@Observable
final class SetupController {
    enum Phase: Equatable { case ready, running, failed(String), done }

    struct Step: Identifiable {
        let id = UUID()
        let title: String
        var state = "running"          // running | done | warn
        var detail = ""
    }

    var phase: Phase = .ready
    var updating = false
    var steps: [Step] = []
    var warnings: [String] = []
    var lastLine = ""

    // Customise (sensible defaults: most people never open it)
    var city = ""
    var wantCute = true
    var wantPhonon = true
    var wantModels = true
    var wantExtraModels = false
    var elevenLabsKey = ""
    var normalVoice = "onwK4e9ZLuTAKqWW03F9"   // Daniel, a stock ElevenLabs voice
    var cuteVoice = ""

    private var process: Process?
    static let expected = ["Tools", "NEXUS itself", "Model server", "Language models", "Voices", "Settings", "Speech recognition"]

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

    var progress: Double {
        let done = Double(steps.filter { $0.state != "running" }.count)
        return min(1, done / Double(Self.expected.count))
    }

    /// "Update NEXUS…" in Settings: the same installer, which keeps your settings.
    func prepareUpdate() {
        guard phase != .running else { return }
        updating = true
        phase = .ready
    }

    func start() {
        guard let script = Self.script else {
            phase = .failed("The installer is missing from this copy of NEXUS.app. Download it again from the Releases page.")
            return
        }
        steps = []
        warnings = []
        lastLine = ""
        phase = .running

        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = [script.path, "--app"]
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin"
        env["NEXUS_CITY"] = city.trimmingCharacters(in: .whitespaces)
        env["WANT_CUTE"] = wantCute ? "y" : "n"
        env["WANT_PHONON"] = wantPhonon ? "y" : "n"
        env["WANT_MODELS"] = wantModels ? "y" : "n"
        env["WANT_EXTRA_MODELS"] = wantExtraModels ? "y" : "n"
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
                    self.phase = proc.terminationStatus == 0
                        ? .done
                        : .failed(self.lastLine.isEmpty ? "Setup stopped (exit \(proc.terminationStatus))." : self.lastLine)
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
        phase = .ready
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
        } else if line == "@@DONE" {
            finishRunning()
            phase = .done
        } else if !line.isEmpty && !line.hasPrefix("@@") {
            lastLine = String(line.prefix(160))
        }
    }
}

struct SetupView: View {
    @Environment(SetupController.self) private var setup
    @Environment(DaemonController.self) private var daemon
    @Environment(AppModel.self) private var app
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                AppIconImage(size: 72)
                Text(title).font(.title2.weight(.semibold))
                Text(subtitle)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 28).padding(.horizontal, 32).padding(.bottom, 20)

            Group {
                switch setup.phase {
                case .ready: ReadyView()
                case .running: ProgressList()
                case .failed(let why): FailedView(why: why)
                case .done: DoneView { finish() }
                }
            }
            .padding(.horizontal, 28).padding(.bottom, 24)
        }
        .frame(width: 520)
    }

    private var title: String {
        switch setup.phase {
        case .done: return setup.updating ? "NEXUS Is Up to Date" : "NEXUS Is Ready"
        case .running: return setup.updating ? "Updating NEXUS" : "Setting Up NEXUS"
        case .failed: return "Setup Didn't Finish"
        case .ready: return setup.updating ? "Update NEXUS" : "Welcome to NEXUS"
        }
    }

    private var subtitle: String {
        switch setup.phase {
        case .running: return "This takes a while the first time: about 10 GB to download. You can keep using your Mac."
        case .done: return "Everything runs on this Mac."
        case .failed: return "Finished parts are kept, so trying again picks up where it stopped."
        case .ready:
            return setup.updating
                ? "Downloads the latest NEXUS. Your settings, memories and models are kept."
                : "A voice assistant that runs entirely on this Mac. Setup downloads its models, voices and speech recognition. No Terminal, no password."
        }
    }

    private func finish() {
        let wasUpdate = setup.updating
        setup.updating = false
        setup.phase = .ready
        if wasUpdate { daemon.restart() } else { daemon.start() }
        dismissWindow(id: "setup")
        app.show(UserDefaults.standard.bool(forKey: "welcomeDone") ? .chat : .permissions)
    }
}

private struct ReadyView: View {
    @Environment(SetupController.self) private var setup
    @State private var customise = false

    var body: some View {
        @Bindable var s = setup
        VStack(alignment: .leading, spacing: 14) {
            Button {
                setup.start()
            } label: {
                Text(setup.updating ? "Update" : "Install").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)

            DisclosureGroup("Customise", isExpanded: $customise) {
                Form {
                    Section {
                        Toggle("Cute mode as well as the normal butler", isOn: $s.wantCute)
                        Toggle("Offline speech recognition (Phonon 2.5)", isOn: $s.wantPhonon)
                        Toggle("Download the language models now", isOn: $s.wantModels)
                        Toggle("Three more models (about 7 GB more)", isOn: $s.wantExtraModels)
                            .disabled(!setup.wantModels)
                        TextField("City, for the weather", text: $s.city, prompt: Text("optional"))
                    }
                    Section {
                        SecureField("ElevenLabs API key", text: $s.elevenLabsKey, prompt: Text("optional: local voices otherwise"))
                        if !setup.elevenLabsKey.isEmpty {
                            TextField("Voice ID, normal mode", text: $s.normalVoice)
                            if setup.wantCute {
                                TextField("Voice ID, cute mode", text: $s.cuteVoice, prompt: Text("optional"))
                            }
                        }
                    } footer: {
                        Text("The key is saved only on this Mac, in ~/.config/nexus/secrets, readable by you alone.")
                    }
                }
                .formStyle(.grouped)
                .scrollDisabled(true)
                .frame(height: setup.elevenLabsKey.isEmpty ? 300 : (setup.wantCute ? 390 : 350))
            }

            Text("Installs into ~/Library/NEXUS with its own Python and Ollama model server. Downloads are checked against their published checksums. Nothing else on your Mac changes, and nothing is added to your login items.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct ProgressList: View {
    @Environment(SetupController.self) private var setup

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ProgressView(value: setup.progress)
            VStack(alignment: .leading, spacing: 10) {
                ForEach(SetupController.expected, id: \.self) { title in
                    let step = setup.steps.first { $0.title == title }
                    HStack(alignment: .top, spacing: 10) {
                        Group {
                            if step == nil {
                                Image(systemName: "circle").foregroundStyle(.tertiary)
                            } else if step?.state == "running" {
                                ProgressView().controlSize(.small)
                            } else if step?.state == "warn" {
                                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                            } else {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                            }
                        }
                        .frame(width: 18)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(title).foregroundStyle(step == nil ? .secondary : .primary)
                            if let d = step?.detail, !d.isEmpty {
                                Text(d).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            }
                        }
                    }
                }
            }
            Text(setup.lastLine)
                .font(.caption.monospaced())
                .foregroundStyle(.tertiary)
                .lineLimit(1)
                .truncationMode(.middle)
            HStack {
                Button("Show Log") { NSWorkspace.shared.open(SetupController.logURL) }
                Spacer()
                Button("Cancel") { setup.cancel() }
            }
        }
    }
}

private struct FailedView: View {
    @Environment(SetupController.self) private var setup
    var why: String

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(why, systemImage: "xmark.octagon.fill")
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Show Log") { NSWorkspace.shared.open(SetupController.logURL) }
                Spacer()
                Button("Try Again") { setup.start() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
    }
}

private struct DoneView: View {
    @Environment(SetupController.self) private var setup
    var start: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !setup.warnings.isEmpty {
                GroupBox("Finished with notes") {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(setup.warnings, id: \.self) { Text("• " + $0).font(.callout) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            Text("NEXUS lives in the menu bar. ⌥Space opens it, ⌃⌥Space talks, or just say “Nexus”.")
                .foregroundStyle(.secondary)
            Button {
                start()
            } label: {
                Text("Start Using NEXUS").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
        }
    }
}
