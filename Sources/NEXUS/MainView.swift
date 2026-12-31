import NexusKit
import SwiftUI

struct MainView: View {
    enum Tab: String, CaseIterable, Identifiable {
        case chat = "Chat", agents = "Agents", memory = "Memory"
        var id: String { rawValue }
        var symbol: String {
            switch self {
            case .chat: return "bubble.left.and.text.bubble.right.fill"
            case .agents: return "bolt.horizontal.fill"
            case .memory: return "books.vertical.fill"
            }
        }
    }

    @Environment(NexusStore.self) private var store
    @Environment(DaemonController.self) private var daemon
    @State private var tab: Tab = .chat
    @Namespace private var tabNS

    var body: some View {
        ZStack(alignment: .bottom) {
            Theme.backdrop.ignoresSafeArea()
            VStack(spacing: 0) {
                header
                tabBar.padding(.horizontal, 16).padding(.bottom, 10)
                Group {
                    if !store.connected {
                        DisconnectedView()
                    } else {
                        switch tab {
                        case .chat: ChatView()
                        case .agents: AgentsView()
                        case .memory: MemoryView()
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            VStack(spacing: 8) {
                ToastStack()
                if let approval = store.approval {
                    ApprovalCard(approval: approval)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .padding(14)
            .animation(.spring(duration: 0.35), value: store.approval?.id)
        }
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Orb(state: store.connected ? store.state : "idle", size: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(store.name.uppercased()).font(.system(size: 15, weight: .heavy, design: .rounded)).tracking(1.5)
                Text(subtitle).font(.system(size: 11, design: .rounded)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            HeaderButton(symbol: store.mode == "cute" ? "heart.fill" : "person.fill", help: "Switch mode") { store.toggleMode() }
                .disabled(!store.cuteEnabled)
            MicToggle()
            HeaderButton(symbol: "square.and.pencil", help: "New conversation") { store.newConversation() }
        }
        .padding(.horizontal, 16).padding(.top, 28).padding(.bottom, 12)
    }

    private var subtitle: String {
        if !store.connected { return daemon.status == "missing" ? "NEXUS isn't installed yet" : "connecting…" }
        if !store.heard.isEmpty && store.state == "listening" { return "“\(store.heard)”" }
        if store.state != "idle" { return store.detail.isEmpty ? store.state : store.detail }
        return store.voiceRunning ? "say “Nexus” · \(store.model)" : "microphone off · \(store.model)"
    }

    private var tabBar: some View {
        HStack(spacing: 4) {
            ForEach(Tab.allCases) { t in
                Button {
                    withAnimation(.spring(duration: 0.3)) { tab = t }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: t.symbol).font(.system(size: 11))
                        Text(t.rawValue).font(.system(size: 12, weight: .semibold, design: .rounded))
                        if t == .agents, store.activeAgent != nil {
                            Circle().fill(Theme.pink).frame(width: 6, height: 6)
                        }
                    }
                    .foregroundStyle(tab == t ? .white : .secondary)
                    .frame(maxWidth: .infinity).padding(.vertical, 8)
                    .background {
                        if tab == t {
                            Capsule().fill(Theme.accent).matchedGeometryEffect(id: "tab", in: tabNS)
                                .shadow(color: Theme.pink.opacity(0.4), radius: 8)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(Capsule().fill(Theme.card))
    }
}

/// The microphone switch: on = listening for the wake word, off = the microphone is closed.
struct MicToggle: View {
    @Environment(NexusStore.self) private var store

    var body: some View {
        let on = store.voiceRunning
        Button { store.setVoice(!on) } label: {
            HStack(spacing: 5) {
                Image(systemName: on ? "mic.fill" : "mic.slash.fill")
                Text(on ? "Mic on" : "Mic off")
            }
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .foregroundStyle(.white)
            .fixedSize()
            .padding(.horizontal, 11).frame(height: 30)
            .background(Capsule().fill(on ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Theme.red)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!store.connected)
        .opacity(store.connected ? 1 : 0.4)
        .help(on ? "The microphone is on: click to turn it off" : "The microphone is off: click to turn it on")
        .accessibilityLabel(on ? "Turn microphone off" : "Turn microphone on")
    }
}

struct HeaderButton: View {
    var symbol: String
    var help: String
    var action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 30, height: 30)
                .background(Circle().fill(hover ? Theme.cardHover : Theme.card))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(help)
    }
}

struct DisconnectedView: View {
    @Environment(DaemonController.self) private var daemon

    var body: some View {
        VStack(spacing: 16) {
            Spacer()
            Orb(state: "thinking", size: 64)
            if daemon.status == "missing" {
                Text("NEXUS isn't set up on this Mac yet").font(.headline)
                Text("Setup downloads the local models and voices (about 10 GB), then this app connects by itself.")
                    .multilineTextAlignment(.center).foregroundStyle(.secondary).font(.callout).padding(.horizontal, 40)
                PillButton(title: "Set up NEXUS", symbol: "arrow.down.circle.fill", prominent: true) { WindowOpener.show("setup") }
            } else if daemon.status == "crashed" {
                Text("NEXUS stopped unexpectedly").font(.headline)
                Text("The log is in ~/Library/Logs/NEXUS/daemon.log").foregroundStyle(.secondary).font(.callout)
                PillButton(title: "Start again", symbol: "arrow.clockwise", prominent: true) { daemon.restart() }
            } else {
                Text("Starting NEXUS…").font(.headline)
                Text("Loading the local models can take a few seconds.").foregroundStyle(.secondary).font(.callout)
            }
            Spacer()
        }
        .padding()
    }
}

struct ToastStack: View {
    @Environment(NexusStore.self) private var store

    var body: some View {
        VStack(spacing: 6) {
            ForEach(store.toasts) { t in
                HStack(spacing: 8) {
                    Image(systemName: icon(t.kind)).foregroundStyle(color(t.kind))
                    Text(t.text).font(.system(size: 12, design: .rounded)).lineLimit(3)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12).padding(.vertical, 9)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .onTapGesture { store.dismiss(t) }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.3), value: store.toasts)
    }

    private func icon(_ k: String) -> String {
        ["success": "checkmark.circle.fill", "warning": "exclamationmark.triangle.fill", "error": "xmark.octagon.fill"][k] ?? "info.circle.fill"
    }
    private func color(_ k: String) -> Color {
        ["success": Theme.green, "warning": Theme.amber, "error": Theme.red][k] ?? Theme.cyan
    }
}

struct ApprovalCard: View {
    let approval: Approval
    @Environment(NexusStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: approval.level >= 3 ? "exclamationmark.shield.fill" : "hand.raised.fill")
                    .foregroundStyle(approval.level >= 3 ? Theme.red : Theme.amber)
                Text("Allow this?").font(.system(size: 13, weight: .bold, design: .rounded))
                Spacer()
                Text(approval.tool).font(.system(size: 10, design: .monospaced)).foregroundStyle(.tertiary)
            }
            Text(approval.summary).font(.system(size: 13, design: .rounded))
            if !approval.reason.isEmpty {
                Text(approval.reason).font(.system(size: 11, design: .rounded)).foregroundStyle(.secondary)
            }
            if !approval.preview.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(approval.preview.split(separator: "\n", omittingEmptySubsequences: false).prefix(200).enumerated()), id: \.offset) { _, line in
                            Text(String(line))
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(line.hasPrefix("+") ? Theme.green : line.hasPrefix("-") ? Theme.red : .secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .frame(maxHeight: 160)
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 8).fill(.black.opacity(0.35)))
            }
            HStack {
                Spacer()
                PillButton(title: "Deny", symbol: "xmark") { store.answer(approval, allow: false) }
                PillButton(title: "Allow", symbol: "checkmark", prominent: true) { store.answer(approval, allow: true) }
            }
        }
        .padding(16)
        .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
            .strokeBorder(approval.level >= 3 ? Theme.red.opacity(0.6) : Theme.amber.opacity(0.5)))
        .shadow(color: .black.opacity(0.4), radius: 20, y: 8)
    }
}
