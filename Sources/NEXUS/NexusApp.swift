import AppKit
import NexusKit
import ServiceManagement
import SwiftUI

@main
struct NexusApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("NEXUS", id: "main") {
            MainView()
                .environment(delegate.store)
                .environment(delegate.daemon)
                .environment(delegate.permissions)
                .frame(minWidth: 420, idealWidth: 460, minHeight: 560, idealHeight: 720)
                .background(OpenWindowBridge())
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultPosition(.topTrailing)

        Window("Set up NEXUS", id: "setup") {
            SetupView()
                .background(OpenWindowBridge())
                .environment(delegate.setup)
                .environment(delegate.daemon)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)

        Window("Welcome to NEXUS", id: "welcome") {
            PermissionsView()
                .background(OpenWindowBridge())
                .environment(delegate.permissions)
                .environment(delegate.daemon)
                .frame(width: 520)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)

        MenuBarExtra {
            MenuBarMenu()
                .background(OpenWindowBridge())
                .environment(delegate.store)
                .environment(delegate.daemon)
        } label: {
            Image(systemName: delegate.store.busy ? "circle.hexagongrid.fill" : "circle.hexagongrid")
        }

        Settings {
            SettingsView()
                .environment(delegate.store)
                .environment(delegate.daemon)
                .environment(delegate.permissions)
                .frame(width: 460)
        }
    }
}

/// SwiftUI's open/dismiss-window actions, kept so AppKit-side events (hotkeys, first run) can use them.
@MainActor
enum WindowOpener {
    static var open: OpenWindowAction?
    static var dismiss: DismissWindowAction?

    static func toggleMain() {
        if let w = NSApp.windows.first(where: { $0.identifier?.rawValue.hasPrefix("main") == true }), w.isVisible {
            if w.isKeyWindow { w.orderOut(nil) } else { w.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true) }
            return
        }
        open?(id: "main")
        NSApp.activate(ignoringOtherApps: true)
    }

    static func show(_ id: String) {
        open?(id: id)
        NSApp.activate(ignoringOtherApps: true)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = NexusStore()
    let daemon = DaemonController()
    let permissions = Permissions()
    let setup = SetupController()
    private var hotkeys: HotKeys?
    private(set) var hud: HUDController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)  // menu-bar app: no Dock icon
        daemon.start()
        store.start()
        hud = HUDController(store: store, daemon: daemon)
        HUDController.shared = hud
        hotkeys = HotKeys([
            // ⌥Space: the fullscreen HUD (Esc closes) · ⌃⌥Space: talk now (no wake word)
            .init(keyCode: 49, modifiers: [.option]) { [weak self] in self?.hud?.toggle() },
            .init(keyCode: 49, modifiers: [.option, .control]) { [weak self] in self?.store.talk() },
        ])
        if daemon.status == "missing" {
            // first launch from the disk image: install NEXUS itself, then the permissions screen
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { WindowOpener.show("setup") }
        } else if !UserDefaults.standard.bool(forKey: "welcomeDone") || !permissions.allGranted {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { WindowOpener.show("welcome") }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        store.stop()
        daemon.stop()  // only if this app started it
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

/// Hands SwiftUI's window actions to WindowOpener as soon as any NEXUS view appears.
struct OpenWindowBridge: View {
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        Color.clear.frame(width: 0, height: 0)
            .onAppear {
                WindowOpener.open = openWindow
                WindowOpener.dismiss = dismissWindow
            }
    }
}

struct MenuBarMenu: View {
    @Environment(NexusStore.self) private var store
    @Environment(DaemonController.self) private var daemon
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Open the HUD  (⌥Space)") { HUDController.shared?.openFull() }
        Button("Open NEXUS window") { openWindow(id: "main"); NSApp.activate(ignoringOtherApps: true) }
        Button("Talk now  (⌃⌥Space)") { store.talk() }
        Divider()
        Button(store.mode == "cute" ? "Switch to normal mode" : "Switch to cute mode") { store.toggleMode() }
            .disabled(!store.cuteEnabled)
        Button(store.voiceRunning ? "Turn voice off" : "Turn voice on") { store.setVoice(!store.voiceRunning) }
        Toggle("Away mode (low power, keeps working)", isOn: Binding(get: { store.awayOn }, set: { store.setAway($0) }))
        Divider()
        Text(store.connected ? "Connected · \(store.model)" : "NEXUS: \(daemon.status)")
        if daemon.status == "missing" {
            Button("Set up NEXUS…") { openWindow(id: "setup"); NSApp.activate(ignoringOtherApps: true) }
        }
        Button("Permissions…") { openWindow(id: "welcome"); NSApp.activate(ignoringOtherApps: true) }
        SettingsLink { Text("Settings…") }
        Divider()
        Button("Quit NEXUS") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}
