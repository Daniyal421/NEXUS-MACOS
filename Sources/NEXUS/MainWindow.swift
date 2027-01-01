import AppKit
import NexusKit
import SwiftUI

enum SidebarSection: String, CaseIterable, Identifiable {
    case chat, agents, activity, memory, skills, phone, permissions, settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .chat: return "Chat"
        case .agents: return "Agents"
        case .activity: return "Activity"
        case .memory: return "Memory"
        case .skills: return "Skills"
        case .phone: return "Phone"
        case .permissions: return "Permissions"
        case .settings: return "Settings"
        }
    }

    var symbol: String {
        switch self {
        case .chat: return "bubble.left.and.bubble.right"
        case .agents: return "point.3.connected.trianglepath.dotted"
        case .activity: return "waveform.path.ecg"
        case .memory: return "books.vertical"
        case .skills: return "sparkles"
        case .phone: return "iphone"
        case .permissions: return "hand.raised"
        case .settings: return "gearshape"
        }
    }

    var shortcut: KeyEquivalent {
        KeyEquivalent(Character(String((SidebarSection.allCases.firstIndex(of: self) ?? 0) + 1)))
    }

    /// Sections that work before NEXUS itself is running.
    var worksOffline: Bool { self == .permissions || self == .settings || self == .skills }

    static let groups: [(String?, [SidebarSection])] = [
        (nil, [.chat, .agents, .activity]),
        ("Library", [.memory, .skills]),
        ("Devices", [.phone]),
        ("This Mac", [.permissions, .settings]),
    ]
}

struct MainWindow: View {
    @Environment(NexusStore.self) private var store
    @Environment(DaemonController.self) private var daemon
    @Environment(Permissions.self) private var permissions
    @Environment(AppModel.self) private var app
    @Environment(Updater.self) private var updater

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            detail
                .navigationTitle(app.section.title)
                .navigationSubtitle(subtitle)
        }
        .frame(minWidth: 760, minHeight: 500)
        .sheet(item: Binding(get: { store.approval }, set: { _ in })) { approval in
            ApprovalSheet(approval: approval)
        }
        .overlay(alignment: .bottom) { ToastStack() }
    }

    private var sidebar: some View {
        List(selection: Binding(get: { app.section }, set: { if let s = $0 { app.section = s } })) {
            ForEach(0..<SidebarSection.groups.count, id: \.self) { i in
                let (title, sections) = SidebarSection.groups[i]
                Section {
                    ForEach(sections) { s in
                        Label(s.title, systemImage: s.symbol)
                            .badge(badge(s))
                            .tag(s)
                    }
                } header: {
                    if let title { Text(title) }
                }
            }
        }
        .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 260)
        .safeAreaInset(edge: .bottom) { sidebarStatus }
    }

    private var sidebarStatus: some View {
        HStack(spacing: 8) {
            StatusDot(color: store.connected ? StatusColor.of(store.state == "idle" ? "online" : store.state) : StatusColor.of(daemon.status))
            VStack(alignment: .leading, spacing: 1) {
                Text(store.connected ? stateTitle(store.state, connected: true) : daemonTitle)
                    .font(.callout.weight(.medium))
                if store.connected && !store.model.isEmpty {
                    Text(store.model).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer()
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
    }

    private var daemonTitle: String {
        switch daemon.status {
        case "missing": return "Not set up"
        case "crashed": return "Stopped unexpectedly"
        case "stopped": return "Stopped"
        default: return "Starting…"
        }
    }

    private func badge(_ s: SidebarSection) -> Int {
        switch s {
        case .agents: return store.agents.filter(\.isActive).count
        case .permissions: return permissions.items.filter { $0.state != .granted }.count
        case .settings: return updater.updateAvailable ? 1 : 0
        default: return 0
        }
    }

    private var subtitle: String {
        switch app.section {
        case .chat: return store.connected ? stateTitle(store.state, connected: true) : ""
        case .memory: return "\(store.library.count) items"
        default: return ""
        }
    }

    @ViewBuilder private var detail: some View {
        if !store.connected && !app.section.worksOffline {
            OfflineView()
        } else {
            switch app.section {
            case .chat: ChatView()
            case .agents: AgentsView()
            case .activity: ActivityView()
            case .memory: MemoryView()
            case .skills: SkillsView()
            case .phone: PhoneView()
            case .permissions: PermissionsView()
            case .settings: SettingsView()
            }
        }
    }
}

/// Shown while NEXUS itself isn't running.
struct OfflineView: View {
    @Environment(DaemonController.self) private var daemon

    var body: some View {
        switch daemon.status {
        case "missing":
            ContentUnavailableView {
                Label("NEXUS Isn't Set Up", systemImage: "arrow.down.circle")
            } description: {
                Text("Setup installs everything NEXUS needs on this Mac. No Terminal, no password, about 10 GB.")
            } actions: {
                Button("Set Up NEXUS…") { WindowOpener.show("setup") }
                    .buttonStyle(.borderedProminent)
            }
        case "crashed", "stopped":
            ContentUnavailableView {
                Label(daemon.status == "crashed" ? "NEXUS Stopped Unexpectedly" : "NEXUS Is Stopped", systemImage: "exclamationmark.triangle")
            } description: {
                Text(daemon.lastError.isEmpty ? "The log says what happened." : daemon.lastError)
            } actions: {
                HStack {
                    Button("Show Log") { NSWorkspace.shared.open(DaemonController.logURL) }
                    Button("Start NEXUS") { daemon.start() }.buttonStyle(.borderedProminent)
                }
            }
        default:
            VStack(spacing: 12) {
                ProgressView()
                Text("Starting NEXUS…").foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// NEXUS asks before anything risky. The daemon enforces this; this is only where you answer.
struct ApprovalSheet: View {
    @Environment(NexusStore.self) private var store
    let approval: Approval

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: approval.level >= 3 ? "exclamationmark.triangle.fill" : "hand.raised.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(approval.level >= 3 ? .red : .orange)
                    .frame(width: 36)
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(store.name) wants to \(approval.summary.isEmpty ? approval.tool : approval.summary)")
                        .font(.headline)
                        .fixedSize(horizontal: false, vertical: true)
                    if !approval.reason.isEmpty {
                        Text(approval.reason).font(.callout).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            if !approval.preview.isEmpty {
                ScrollView {
                    Text(approval.preview)
                        .font(.system(.callout, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                }
                .frame(maxHeight: 180)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .textBackgroundColor)))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color(nsColor: .separatorColor)))
            }
            HStack {
                Text(approval.tool).font(.caption.monospaced()).foregroundStyle(.tertiary)
                Spacer()
                Button("Don't Allow") { store.answer(approval, allow: false) }
                    .keyboardShortcut(.cancelAction)
                Button("Allow") { store.answer(approval, allow: true) }
                    .buttonStyle(.borderedProminent)
                    .tint(approval.level >= 3 ? .red : .accentColor)
            }
        }
        .padding(20)
        .frame(width: 460)
        .interactiveDismissDisabled()
    }
}

struct ToastStack: View {
    @Environment(NexusStore.self) private var store

    var body: some View {
        VStack(spacing: 8) {
            ForEach(store.toasts) { t in
                Label(t.text, systemImage: icon(t.kind))
                    .font(.callout)
                    .symbolRenderingMode(.multicolor)
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .background(.regularMaterial, in: Capsule())
                    .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
                    .onTapGesture { store.dismiss(t) }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(.bottom, 70)
        .animation(.snappy, value: store.toasts)
    }

    private func icon(_ kind: String) -> String {
        switch kind {
        case "error": return "xmark.octagon.fill"
        case "warning": return "exclamationmark.triangle.fill"
        case "success": return "checkmark.circle.fill"
        default: return "info.circle.fill"
        }
    }
}
