import AppKit
import SwiftUI

/// The few shared bits of styling. Everything else is stock macOS: system font, accent colour,
/// materials and controls, so NEXUS follows Light/Dark mode and your accent colour.
enum StatusColor {
    static func of(_ state: String) -> Color {
        switch state.lowercased() {
        case "ok", "running", "done", "completed", "granted", "ready", "online", "speaking", "listening":
            return .green
        case "degraded", "paused", "warn", "not asked", "planning", "awaiting_approval", "indexing", "thinking", "working", "starting":
            return .orange
        case "down", "failed", "error", "denied", "crashed", "stopped", "missing", "offline":
            return .red
        default:
            return .secondary
        }
    }
}

struct StatusDot: View {
    var color: Color
    var body: some View {
        Circle().fill(color).frame(width: 8, height: 8)
    }
}

/// A coloured rounded-square icon, as in System Settings.
struct SettingsIcon: View {
    var symbol: String
    var color: Color
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 26, height: 26)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(color.gradient))
    }
}

/// NEXUS's app icon, for headers.
struct AppIconImage: View {
    var size: CGFloat
    var body: some View {
        Image(nsImage: NSApp.applicationIconImage)
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
    }
}

extension String {
    /// "awaiting_approval" → "Awaiting approval"
    var humanized: String {
        let s = replacingOccurrences(of: "_", with: " ")
        return s.prefix(1).uppercased() + s.dropFirst()
    }
}

/// What the assistant is doing, in words.
func stateTitle(_ state: String, connected: Bool) -> String {
    guard connected else { return "Offline" }
    switch state {
    case "idle": return "Ready"
    case "listening": return "Listening…"
    case "thinking": return "Thinking…"
    case "speaking": return "Speaking…"
    case "working": return "Working…"
    case "approval": return "Waiting for your approval"
    default: return state.humanized
    }
}
