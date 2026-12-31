import AppKit
import ApplicationServices
import AVFoundation
import CoreGraphics
import Observation

/// The four macOS permissions NEXUS needs, checked live. Nothing is granted silently: each button
/// opens the system prompt or the right page of System Settings, and you decide there.
@MainActor
@Observable
final class Permissions {
    enum State: String { case granted, denied, notAsked = "not asked", unknown }

    struct Item: Identifiable, Equatable {
        let id: String
        let title: String
        let why: String
        let symbol: String
        var state: State
    }

    private(set) var items: [Item] = []
    var allGranted: Bool { items.allSatisfy { $0.state == .granted } }

    init() { refresh() }

    func refresh() {
        let now = [
            Item(id: "microphone", title: "Microphone", why: "to hear you say “Nexus” and your requests (processed on this Mac)",
                 symbol: "mic.fill", state: microphone()),
            Item(id: "accessibility", title: "Accessibility", why: "to work with windows, type and press shortcuts when you ask",
                 symbol: "accessibility", state: AXIsProcessTrusted() ? .granted : .notAsked),
            Item(id: "screen", title: "Screen Recording", why: "to answer “what's on my screen?” — only when you ask; nothing is stored",
                 symbol: "rectangle.dashed.badge.record", state: CGPreflightScreenCaptureAccess() ? .granted : .notAsked),
            Item(id: "automation", title: "Automation", why: "to control System Events and apps through AppleScript",
                 symbol: "gearshape.2.fill", state: automation(ask: false)),
        ]
        if now != items { items = now }  // checked every 1.5 s: only redraw when something changed
    }

    func request(_ id: String) {
        switch id {
        case "microphone":
            if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
                AVCaptureDevice.requestAccess(for: .audio) { _ in Task { @MainActor in self.refresh() } }
            } else {
                open("Privacy_Microphone")
            }
        case "accessibility":
            let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            if !AXIsProcessTrustedWithOptions(opts) { open("Privacy_Accessibility") }
        case "screen":
            if !CGRequestScreenCaptureAccess() { open("Privacy_ScreenCapture") }
        case "automation":
            if automation(ask: true) != .granted { open("Privacy_Automation") }
        default:
            break
        }
        refresh()
    }

    private func open(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
            NSWorkspace.shared.open(url)
        }
    }

    private func microphone() -> State {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return .granted
        case .denied, .restricted: return .denied
        case .notDetermined: return .notAsked
        @unknown default: return .unknown
        }
    }

    /// Whether NEXUS may send Apple Events to System Events (asks the first time when `ask` is true).
    private func automation(ask: Bool) -> State {
        let bundle = "com.apple.systemevents"
        if NSRunningApplication.runningApplications(withBundleIdentifier: bundle).isEmpty {
            if !ask { return .notAsked }
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) {
                let cfg = NSWorkspace.OpenConfiguration()
                cfg.activates = false
                NSWorkspace.shared.openApplication(at: url, configuration: cfg)
                Thread.sleep(forTimeInterval: 0.8)
            }
        }
        var target = AEAddressDesc()
        let created = bundle.withCString { ptr in
            AECreateDesc(DescType(typeApplicationBundleID), ptr, strlen(ptr), &target)
        }
        guard created == noErr else { return .unknown }
        defer { AEDisposeDesc(&target) }
        let status = AEDeterminePermissionToAutomateTarget(&target, AEEventClass(typeWildCard), AEEventID(typeWildCard), ask)
        switch status {
        case noErr: return .granted
        case OSStatus(errAEEventNotPermitted): return .denied
        case OSStatus(errAEEventWouldRequireUserConsent): return .notAsked
        default: return .unknown
        }
    }
}
