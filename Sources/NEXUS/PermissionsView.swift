import SwiftUI

/// What NEXUS needs from macOS and why. Each is granted by you, in macOS's own prompt or in
/// System Settings; nothing here grants anything by itself.
struct PermissionsView: View {
    @Environment(Permissions.self) private var permissions
    private let timer = Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            Section {
                ForEach(permissions.items) { item in
                    HStack(spacing: 12) {
                        SettingsIcon(symbol: item.symbol, color: color(item.id))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title)
                            Text(item.why.prefix(1).uppercased() + item.why.dropFirst())
                                .font(.caption).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                        if item.state == .granted {
                            Label("Allowed", systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                        } else {
                            Button(item.state == .denied ? "Open System Settings" : "Allow…") {
                                permissions.request(item.id)
                            }
                        }
                    }
                    .padding(.vertical, 3)
                }
            } header: {
                Text(permissions.allGranted ? "All set" : "NEXUS needs these to hear you and help on your Mac")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text("macOS asks you for each one, and you can change them any time in System Settings → Privacy & Security. NEXUS still asks you before anything risky.")
                    Text("After allowing Accessibility or Screen Recording, macOS may ask you to reopen NEXUS.")
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            permissions.refresh()
            UserDefaults.standard.set(true, forKey: "welcomeDone")
        }
        .onReceive(timer) { _ in permissions.refresh() }
    }

    private func color(_ id: String) -> Color {
        switch id {
        case "microphone": return .orange
        case "accessibility": return .blue
        case "screen": return .purple
        default: return .gray
        }
    }
}
