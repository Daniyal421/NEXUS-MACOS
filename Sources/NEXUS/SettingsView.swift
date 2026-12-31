import AppKit
import NexusKit
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @Environment(NexusStore.self) private var store
    @Environment(DaemonController.self) private var daemon
    @Environment(Permissions.self) private var permissions
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError = ""

    var body: some View {
        Form {
            Section("Assistant") {
                Toggle("Voice (wake word “Nexus”)", isOn: Binding(get: { store.voiceRunning }, set: { store.setVoice($0) }))
                if store.cuteEnabled {
                    Picker("Mode", selection: Binding(get: { store.mode }, set: { if $0 != store.mode { store.toggleMode() } })) {
                        Text("Normal").tag("normal")
                        Text("Cute").tag("cute")
                    }
                }
                LabeledContent("Model", value: store.model.isEmpty ? "—" : store.model)
                LabeledContent("Shortcuts", value: "⌥Space HUD · ⌃⌥Space talk")
            }
            Section("HUD") {
                // saved in NEXUS's config.toml ([ui] hud_*), shared with the Linux versions
                Toggle("Float the core over the screen on the wake word",
                       isOn: Binding(get: { store.hudOnWake }, set: { store.setHudPref("on_wake", $0) }))
                Toggle("Start-up sequence when NEXUS comes online",
                       isOn: Binding(get: { store.hudBoot }, set: { store.setHudPref("boot", $0) }))
                Toggle("Sound effects", isOn: Binding(get: { store.hudSounds }, set: { store.setHudPref("sounds", $0) }))
            }
            Section("Startup") {
                // Off until you turn it on: NEXUS never changes your login items by itself.
                Toggle("Open NEXUS when I log in", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, on in
                        do {
                            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                            loginError = ""
                        } catch {
                            loginError = error.localizedDescription
                            launchAtLogin = SMAppService.mainApp.status == .enabled
                        }
                    }
                if !loginError.isEmpty { Text(loginError).font(.caption).foregroundStyle(Theme.red) }
            }
            Section("NEXUS service") {
                LabeledContent("Status", value: daemon.status)
                if let exe = daemon.executable { LabeledContent("Program", value: exe).lineLimit(1).truncationMode(.middle) }
                HStack {
                    Button("Restart NEXUS") { daemon.restart() }
                    Button("Open config file") {
                        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/nexus/config.toml")
                        NSWorkspace.shared.open(url)
                    }
                    Button("Show log") { NSWorkspace.shared.activateFileViewerSelecting([DaemonController.logURL]) }
                }
            }
            Section("Permissions") {
                ForEach(permissions.items) { item in
                    LabeledContent(item.title) {
                        Text(item.state.rawValue).foregroundStyle(Theme.stateColor(item.state.rawValue))
                    }
                }
                Button("Review permissions…") { WindowOpener.show("welcome") }
            }
        }
        .formStyle(.grouped)
        .onAppear { permissions.refresh() }
    }
}
