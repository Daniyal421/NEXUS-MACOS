import SwiftUI

/// First-run screen: what NEXUS needs and why, each granted by you in macOS's own prompt.
struct PermissionsView: View {
    @Environment(Permissions.self) private var permissions
    @Environment(DaemonController.self) private var daemon
    @Environment(\.dismissWindow) private var dismissWindow
    private let timer = Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                Orb(state: "idle", size: 46)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Welcome to NEXUS").font(.system(size: 22, weight: .heavy, design: .rounded))
                    Text("Your models, voices and memories stay on this Mac.").foregroundStyle(.secondary).font(.callout)
                }
            }
            Text("NEXUS needs a few permissions to hear you and help on your Mac. macOS asks you for each one; you can change them any time in System Settings → Privacy & Security. NEXUS still asks before anything risky.")
                .font(.system(size: 12, design: .rounded)).foregroundStyle(.secondary)

            VStack(spacing: 10) {
                ForEach(permissions.items) { item in
                    HStack(spacing: 12) {
                        Image(systemName: item.symbol).font(.system(size: 16)).foregroundStyle(Theme.accent).frame(width: 26)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title).font(.system(size: 13, weight: .semibold, design: .rounded))
                            Text(item.why).font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if item.state == .granted {
                            Label("Allowed", systemImage: "checkmark.circle.fill").labelStyle(.titleAndIcon)
                                .font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.green)
                        } else {
                            PillButton(title: item.state == .denied ? "Open Settings" : "Allow…", prominent: true) {
                                permissions.request(item.id)
                            }
                        }
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.card))
                }
            }

            if daemon.status == "missing" {
                Label("NEXUS itself isn't installed yet: run scripts/install.sh from the NEXUS-MACOS repo.", systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 11)).foregroundStyle(Theme.amber)
            }
            Text("After allowing Accessibility or Screen Recording, macOS may ask you to reopen NEXUS.")
                .font(.system(size: 10)).foregroundStyle(.tertiary)

            HStack {
                Button("Skip for now") { finish() }.buttonStyle(.plain).foregroundStyle(.secondary)
                Spacer()
                PillButton(title: permissions.allGranted ? "Start using NEXUS" : "Continue", symbol: "arrow.right", prominent: true) { finish() }
            }
        }
        .padding(28)
        .background(Theme.backdrop)
        .preferredColorScheme(.dark)
        .onReceive(timer) { _ in permissions.refresh() }
    }

    private func finish() {
        UserDefaults.standard.set(true, forKey: "welcomeDone")
        dismissWindow(id: "welcome")
        WindowOpener.show("main")
    }
}
