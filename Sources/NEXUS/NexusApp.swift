import AppKit
import NexusKit
import SwiftUI

@main
struct NexusApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("NEXUS", id: "main") {
            MainWindow()
                .environment(delegate.store)
                .environment(delegate.daemon)
                .environment(delegate.permissions)
                .environment(delegate.setup)
                .environment(delegate.app)
                .environment(delegate.updater)
                .background(OpenWindowBridge())
        }
        .defaultSize(width: 980, height: 680)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") {
                    delegate.app.show(.settings)
                    Task { await delegate.updater.check() }
                }
            }
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { delegate.app.show(.settings) }
                    .keyboardShortcut(",")
            }
            CommandGroup(replacing: .newItem) {
                Button("New Conversation") { delegate.store.newConversation(); delegate.app.show(.chat) }
                    .keyboardShortcut("n")
            }
            CommandMenu("Assistant") {
                Button("Talk Now") { delegate.store.talk() }
                    .keyboardShortcut(.space, modifiers: [.control, .option])
                Button(delegate.store.voiceRunning ? "Turn Microphone Off" : "Turn Microphone On") {
                    delegate.store.setVoice(!delegate.store.voiceRunning)
                }
                Divider()
                ForEach(SidebarSection.allCases) { section in
                    Button(section.title) { delegate.app.show(section) }
                        .keyboardShortcut(section.shortcut, modifiers: .command)
                }
            }
        }

        Window("Set Up NEXUS", id: "setup") {
            SetupView()
                .environment(delegate.setup)
                .environment(delegate.daemon)
                .environment(delegate.app)
                .environment(delegate.updater)
                .background(OpenWindowBridge())
        }
        .windowResizability(.contentSize)
        .windowStyle(.hiddenTitleBar)

        MenuBarExtra {
            MenuBarPanel()
                .environment(delegate.store)
                .environment(delegate.daemon)
                .environment(delegate.app)
                .environment(delegate.updater)
                .background(OpenWindowBridge())
        } label: {
            Image(systemName: menuBarSymbol)
        }
        .menuBarExtraStyle(.window)
    }

    private var menuBarSymbol: String {
        switch delegate.store.state {
        case "listening": return "waveform"
        case "thinking", "working": return "circle.hexagongrid.fill"
        default: return delegate.store.approval != nil ? "exclamationmark.circle" : "circle.hexagongrid"
        }
    }
}

/// Which section of the main window is showing, shared by the menu-bar panel, hotkeys and menus.
@MainActor
@Observable
final class AppModel {
    var section: SidebarSection = .chat
    /// Text to put in the chat box (from Skills' "Try it").
    var draft: String?

    func show(_ section: SidebarSection) {
        self.section = section
        WindowOpener.showMain()
    }
}

/// SwiftUI's open-window action, kept so AppKit-side events (hotkeys, first run) can use it.
@MainActor
enum WindowOpener {
    static var open: OpenWindowAction?

    static var mainWindow: NSWindow? {
        NSApp.windows.first { $0.identifier?.rawValue.hasPrefix("main") == true }
    }

    static func showMain() {
        if let w = mainWindow, w.isVisible {
            w.makeKeyAndOrderFront(nil)
        } else {
            open?(id: "main")
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    static func toggleMain() {
        if let w = mainWindow, w.isVisible, w.isKeyWindow, NSApp.isActive {
            w.orderOut(nil)
            AppDelegate.windowsChanged()
        } else {
            showMain()
        }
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
    let app = AppModel()
    let updater = Updater()
    private var hotkeys: HotKeys?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)  // lives in the menu bar; shows in the Dock while a window is open
        daemon.start()
        store.start()
        hotkeys = HotKeys([
            // ⌥Space: open / close NEXUS · ⌃⌥Space: talk now (no wake word)
            .init(keyCode: 49, modifiers: [.option]) { WindowOpener.toggleMain() },
            .init(keyCode: 49, modifiers: [.option, .control]) { [weak self] in self?.store.talk() },
        ])
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { AppDelegate.windowsChanged() } }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [self] in
            // for screenshots in CI: NEXUS_OPEN_SECTION=skills opens that section straight away
            let env = ProcessInfo.processInfo.environment
            if env["NEXUS_SELF_UPDATE_TEST"] == "1" {
                // CI: update this copy from the latest release with no clicks
                Task { await updater.check(); await updater.install() }
                return
            }
            if UserDefaults.standard.bool(forKey: "updateCoreAfterAppUpdate") {
                UserDefaults.standard.set(false, forKey: "updateCoreAfterAppUpdate")
                if daemon.status != "missing" {
                    // the app was just updated: bring NEXUS itself up to date too (keeps settings)
                    setup.prepareUpdate()
                    setup.start()
                    WindowOpener.show("setup")
                    return
                }
            }
            updater.checkIfDue()
            if let name = env["NEXUS_OPEN_SECTION"], let section = SidebarSection(rawValue: name) {
                app.show(section)
            } else if daemon.status == "missing" {
                WindowOpener.show("setup")   // first launch from the disk image
            } else if !UserDefaults.standard.bool(forKey: "welcomeDone") && !permissions.allGranted {
                app.show(.permissions)
            }
        }
    }

    /// Dock icon and ⌘Tab only while a NEXUS window is open, like other menu-bar apps.
    static func windowsChanged() {
        let open = NSApp.windows.contains { w in
            w.isVisible && w.canBecomeMain && !(w.className.contains("MenuBarExtra") || w.className.contains("StatusBar"))
        }
        let policy: NSApplication.ActivationPolicy = open ? .regular : .accessory
        if NSApp.activationPolicy() != policy { NSApp.setActivationPolicy(policy) }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { WindowOpener.showMain() }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        store.stop()
        daemon.stopAll()  // only what this app started
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

/// Hands SwiftUI's open-window action to WindowOpener as soon as any NEXUS view appears.
struct OpenWindowBridge: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Color.clear.frame(width: 0, height: 0)
            .onAppear {
                WindowOpener.open = openWindow
                AppDelegate.windowsChanged()
            }
    }
}
