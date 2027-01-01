import AppKit
import NexusKit
import SwiftUI

/// The menu-bar panel: status, a quick question, approvals and the main switches.
struct MenuBarPanel: View {
    @Environment(NexusStore.self) private var store
    @Environment(DaemonController.self) private var daemon
    @Environment(AppModel.self) private var app
    @Environment(Updater.self) private var updater
    @State private var draft = ""

    private var lastReply: String? {
        if !store.streaming.isEmpty { return store.streaming }
        return store.conversation.last(where: { $0.role != .user })?.text
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header

            if case .available(let version) = updater.state {
                HStack {
                    Label("NEXUS \(version) is available", systemImage: "arrow.down.circle.fill")
                        .font(.callout)
                    Spacer()
                    Button("Update") { Task { await updater.install() } }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.accentColor.opacity(0.1)))
            }

            if store.connected {
                if let a = store.approval {
                    approval(a)
                }
                if let reply = lastReply {
                    Text(markdown(reply))
                        .font(.callout)
                        .lineLimit(4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.quaternary.opacity(0.5)))
                }
                TextField("Ask \(store.name)…", text: $draft)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { store.submit(draft); draft = "" }
                HStack(spacing: 0) {
                    Tile(title: "Microphone", symbol: store.voiceRunning ? "mic.fill" : "mic.slash.fill", on: store.voiceRunning) {
                        store.setVoice(!store.voiceRunning)
                    }
                    Tile(title: "Away", symbol: "moon.fill", on: store.awayOn) { store.setAway(!store.awayOn) }
                    if store.cuteEnabled {
                        Tile(title: "Cute", symbol: "sparkles", on: store.mode == "cute") { store.toggleMode() }
                    }
                    Tile(title: "Talk", symbol: "waveform", on: store.state == "listening") { store.talk() }
                }
            } else if daemon.status == "missing" {
                Text("NEXUS isn't set up on this Mac yet.").foregroundStyle(.secondary)
                Button("Set Up NEXUS…") { WindowOpener.show("setup") }
                    .buttonStyle(.borderedProminent)
            } else if daemon.status == "crashed" || daemon.status == "stopped" {
                Text("NEXUS isn't running.").foregroundStyle(.secondary)
                Button("Start NEXUS") { daemon.start() }
            }

            Divider()
            VStack(spacing: 2) {
                MenuRow(title: "Open NEXUS", shortcut: "⌥Space") { app.show(.chat) }
                MenuRow(title: "Settings…", shortcut: "⌘,") { app.show(.settings) }
                MenuRow(title: "Quit NEXUS", shortcut: "⌘Q") { NSApp.terminate(nil) }
            }
        }
        .padding(14)
        .frame(width: 320)
    }

    private var header: some View {
        HStack(spacing: 10) {
            AppIconImage(size: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(store.name).font(.headline)
                Text(status).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            StatusDot(color: store.connected ? StatusColor.of(store.state == "idle" ? "online" : store.state) : StatusColor.of(daemon.status))
        }
    }

    private var status: String {
        if store.connected {
            let s = stateTitle(store.state, connected: true)
            return store.model.isEmpty ? s : "\(s) · \(store.model)"
        }
        switch daemon.status {
        case "missing": return "Not set up"
        case "crashed", "stopped": return "Stopped"
        default: return "Starting…"
        }
    }

    private func approval(_ a: Approval) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Wants to \(a.summary.isEmpty ? a.tool : a.summary)", systemImage: "hand.raised.fill")
                .font(.callout.weight(.semibold))
                .foregroundStyle(a.level >= 3 ? .red : .orange)
            if !a.reason.isEmpty {
                Text(a.reason).font(.caption).foregroundStyle(.secondary).lineLimit(3)
            }
            HStack {
                Button("Details") { app.show(.chat) }
                Spacer()
                Button("Don't Allow") { store.answer(a, allow: false) }
                Button("Allow") { store.answer(a, allow: true) }
                    .buttonStyle(.borderedProminent)
                    .tint(a.level >= 3 ? .red : .accentColor)
            }
            .controlSize(.small)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.orange.opacity(0.1)))
    }
}

/// A round toggle with a caption, as in Control Center.
private struct Tile: View {
    var title: String
    var symbol: String
    var on: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(on ? Color.white : Color.primary)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(on ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.quaternary)))
                Text(title).font(.caption2).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// A menu-style row with hover highlight.
private struct MenuRow: View {
    var title: String
    var shortcut: String
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title)
                Spacer()
                Text(shortcut).foregroundStyle(hovering ? Color.white.opacity(0.8) : Color.secondary)
            }
            .foregroundStyle(hovering ? Color.white : Color.primary)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 5).fill(hovering ? Color.accentColor : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
