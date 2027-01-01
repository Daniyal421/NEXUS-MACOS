import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins
import NexusKit
import SwiftUI

struct PhoneView: View {
    @Environment(NexusStore.self) private var store
    @Environment(DaemonController.self) private var daemon
    @State private var settingUp = false
    @State private var setupOutput = ""
    @State private var forgetting: PhoneDevice?
    @State private var confirmTurnOn = false

    var body: some View {
        Form {
            if store.phoneAppRunning {
                Section {
                    LabeledContent("Address") {
                        Text(store.phoneURL).textSelection(.enabled).foregroundStyle(.secondary)
                    }
                    if let pair = store.pairing {
                        PairingRow(pair: pair)
                    } else {
                        HStack {
                            Spacer()
                            Button("Pair a Phone…") { store.pairPhone() }.buttonStyle(.borderedProminent)
                        }
                    }
                } header: {
                    Text("Phone app")
                } footer: {
                    Text("A private web app served by this Mac. Nothing goes through a cloud service.")
                }

                Section("Paired phones") {
                    if store.phones.isEmpty {
                        Text("No phones yet.").foregroundStyle(.secondary)
                    }
                    ForEach(store.phones) { d in
                        HStack(spacing: 12) {
                            SettingsIcon(symbol: "iphone", color: d.connected ? .green : .gray)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(d.name)
                                Group {
                                    if d.connected { Text("Connected now") } else { Text("Last seen \(d.lastSeen, style: .relative) ago") }
                                }
                                .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("Can approve actions").foregroundStyle(.secondary)
                            Toggle("Can approve actions", isOn: Binding(get: { d.canApprove }, set: { store.setPhoneApprovals(d.id, $0) }))
                                .toggleStyle(.switch).controlSize(.small).labelsHidden()
                            Button("Forget…", role: .destructive) { forgetting = d }
                                .buttonStyle(.borderless)
                        }
                    }
                }
            } else {
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("The phone app is off", systemImage: "iphone.slash").font(.headline)
                        Text("Talk to \(store.name), approve actions and turn on Away mode from your iPhone. It's a web app this Mac serves over Tailscale, your private network, so it works away from home too.")
                            .foregroundStyle(.secondary)
                        Text("Needs the free Tailscale app on this Mac and your phone, signed in to the same account.")
                            .font(.caption).foregroundStyle(.secondary)
                        HStack {
                            Link("Get Tailscale", destination: URL(string: "https://tailscale.com/download/mac")!)
                            Spacer()
                            if settingUp { ProgressView().controlSize(.small) }
                            Button("Turn On Phone App…") { confirmTurnOn = true }
                                .buttonStyle(.borderedProminent)
                                .disabled(settingUp)
                        }
                        if !setupOutput.isEmpty {
                            Text(setupOutput)
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }

            Section {
                Toggle("Away mode", isOn: Binding(get: { store.awayOn }, set: { store.setAway($0) }))
                if store.awayOn && !store.awaySteps.isEmpty {
                    ForEach(store.awaySteps, id: \.self) { Label($0, systemImage: "checkmark").foregroundStyle(.secondary) }
                }
            } header: {
                Text("Away")
            } footer: {
                Text("When you leave your Mac: the screen is dimmed and locked and it saves power, while \(store.name) keeps working and you can reach it from your phone.")
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Turn on the phone app?", isPresented: $confirmTurnOn) {
            Button("Turn On") { turnOn() }
        } message: {
            Text("This runs “tailscale serve” to publish NEXUS's phone app to your own Tailscale devices only (not the internet), turns it on in NEXUS's settings and restarts NEXUS. To undo it later: tailscale serve --https=443 off.")
        }
        .confirmationDialog("Forget “\(forgetting?.name ?? "")”?", isPresented: Binding(get: { forgetting != nil }, set: { if !$0 { forgetting = nil } })) {
            Button("Forget Phone", role: .destructive) { if let d = forgetting { store.forgetPhone(d.id) }; forgetting = nil }
        } message: {
            Text("It's disconnected now and has to be paired again to use NEXUS.")
        }
    }

    /// Turns on the phone app in NEXUS's settings (you clicked the button), then restarts NEXUS.
    private func turnOn() {
        settingUp = true
        setupOutput = ""
        Task {
            let (status, out) = await DaemonController.runNexus(["--setup-phone", "--yes"])
            settingUp = false
            let lines = out.split(separator: "\n").suffix(6).joined(separator: "\n")
            setupOutput = status == 0 ? "" : lines
            if status == 0 { daemon.restart() }
        }
    }
}

/// The QR code for pairing, with its one-time code and countdown.
struct PairingRow: View {
    @Environment(NexusStore.self) private var store
    let pair: PairInfo

    var body: some View {
        HStack(alignment: .top, spacing: 20) {
            QRCode(text: pair.link)
                .frame(width: 168, height: 168)
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 10).fill(.white))
            VStack(alignment: .leading, spacing: 8) {
                Text("Scan with your iPhone's camera").font(.headline)
                Text("Open the link, then add it to your Home Screen (Share → Add to Home Screen).")
                    .foregroundStyle(.secondary)
                LabeledContent("Code") {
                    Text(pair.code).font(.title3.monospaced().weight(.semibold)).textSelection(.enabled)
                }
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    let left = max(0, Int(pair.expires.timeIntervalSince(ctx.date)))
                    Text(left > 0 ? "Expires in \(left / 60):\(String(format: "%02d", left % 60))" : "Expired")
                        .font(.caption).foregroundStyle(left > 0 ? Color.secondary : Color.red)
                        .monospacedDigit()
                }
                HStack {
                    Button("New Code") { store.pairPhone() }
                    Button("Done") { store.endPairing() }
                }
            }
        }
        .padding(.vertical, 6)
    }
}

struct QRCode: View {
    let text: String

    var body: some View {
        if let image = Self.render(text) {
            Image(nsImage: image).interpolation(.none).resizable().scaledToFit()
        } else {
            Image(systemName: "qrcode").resizable().scaledToFit().foregroundStyle(.secondary)
        }
    }

    static func render(_ text: String) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let out = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)) else { return nil }
        let rep = NSCIImageRep(ciImage: out)
        let image = NSImage(size: rep.size)
        image.addRepresentation(rep)
        return image
    }
}
