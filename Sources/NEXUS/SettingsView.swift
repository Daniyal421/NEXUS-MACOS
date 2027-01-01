import AppKit
import NexusKit
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @Environment(NexusStore.self) private var store
    @Environment(DaemonController.self) private var daemon
    @Environment(SetupController.self) private var setup
    @Environment(Updater.self) private var updater
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError = ""

    var body: some View {
        Form {
            Section("Voice") {
                Toggle("Listen for “\(store.wakeWord.capitalized)”", isOn: Binding(get: { store.voiceRunning }, set: { store.setVoice($0) }))
                    .disabled(!store.connected)
                if store.cuteEnabled {
                    Picker("Personality", selection: Binding(get: { store.mode }, set: { if $0 != store.mode { store.toggleMode() } })) {
                        Text("Normal").tag("normal")
                        Text("Cute").tag("cute")
                    }
                    .disabled(!store.connected)
                }
            }

            Section {
                if store.models.isEmpty {
                    LabeledContent("Language model", value: store.model.isEmpty ? "—" : store.model)
                } else {
                    Picker("Language model", selection: Binding(get: { store.model }, set: { store.switchModel($0) })) {
                        ForEach(store.models, id: \.self) { Text($0).tag($0) }
                    }
                }
            } header: {
                Text("Model")
            } footer: {
                Text("Runs on this Mac through Ollama. Changes apply straight away.")
            }

            Section("General") {
                // Off until you turn it on: NEXUS never changes your login items by itself.
                Toggle("Open NEXUS when I log in", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, on in setLoginItem(on) }
                if !loginError.isEmpty {
                    Text(loginError).font(.caption).foregroundStyle(.red)
                }
                LabeledContent("Open or close NEXUS", value: "⌥Space")
                LabeledContent("Talk without the wake word", value: "⌃⌥Space")
            }

            Section {
                LabeledContent("This app", value: "Version \(Updater.currentVersion)")
                HStack {
                    switch updater.state {
                    case .checking:
                        ProgressView().controlSize(.small)
                        Text("Checking…").foregroundStyle(.secondary)
                    case .upToDate:
                        Label("Up to date", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    case .available(let v):
                        Label("Version \(v) is available", systemImage: "arrow.down.circle.fill").foregroundStyle(.tint)
                    case .downloading:
                        ProgressView().controlSize(.small)
                        Text("Downloading…").foregroundStyle(.secondary)
                    case .installing:
                        ProgressView().controlSize(.small)
                        Text("Installing: NEXUS will reopen by itself").foregroundStyle(.secondary)
                    case .failed(let why):
                        Label(why, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    case .idle:
                        EmptyView()
                    }
                    Spacer()
                    if case .available(let v) = updater.state {
                        Button("Update to \(v)") { Task { await updater.install() } }
                            .buttonStyle(.borderedProminent)
                    } else if updater.state != .downloading && updater.state != .installing {
                        Button("Check for Updates") { Task { await updater.check() } }
                            .disabled(updater.state == .checking)
                    }
                }
                Toggle("Check for updates automatically", isOn: Binding(get: { updater.autoCheck }, set: { updater.autoCheck = $0 }))
            } header: {
                Text("Updates")
            } footer: {
                Text("Updating downloads the new version, checks it, quits, swaps the app and reopens it, then brings NEXUS itself up to date. Your settings, memories and models are kept. Checking asks github.com for the latest version once a day; nothing about you is sent.")
            }

            Section {
                LabeledContent("NEXUS") {
                    HStack(spacing: 6) {
                        StatusDot(color: store.connected ? .green : StatusColor.of(daemon.status))
                        Text(store.connected ? "Running" : daemon.status.humanized)
                    }
                }
                LabeledContent("Model server") {
                    HStack(spacing: 6) {
                        StatusDot(color: StatusColor.of(daemon.ollamaStatus == "running" ? "ok" : daemon.ollamaStatus))
                        Text(daemon.ollamaStatus.humanized)
                    }
                }
                if !store.version.isEmpty { LabeledContent("Version", value: store.version) }
                HStack {
                    if daemon.status == "missing" {
                        Button("Set Up NEXUS…") { WindowOpener.show("setup") }
                    } else {
                        Button(store.connected ? "Restart NEXUS" : "Start NEXUS") {
                            if store.connected { daemon.restart() } else { daemon.start() }
                        }
                        Button("Update NEXUS…") {
                            setup.prepareUpdate()
                            WindowOpener.show("setup")
                        }
                        .disabled(setup.phase == .running)
                    }
                    Spacer()
                    Button("Open Settings File") {
                        let path = store.configFile.isEmpty ? "~/.config/nexus/config.toml" : store.configFile
                        NSWorkspace.shared.open(URL(fileURLWithPath: (path as NSString).expandingTildeInPath))
                    }
                    Button("Show Logs") { NSWorkspace.shared.activateFileViewerSelecting([DaemonController.logURL]) }
                }
            } header: {
                Text("Service")
            } footer: {
                Text("NEXUS and its model server run while this app is open and stop when you quit it. Restart NEXUS after editing the settings file.")
            }
        }
        .formStyle(.grouped)
        .onAppear { if store.connected { store.loadModels() } }
    }

    private func setLoginItem(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = ""
        } catch {
            loginError = error.localizedDescription
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}
