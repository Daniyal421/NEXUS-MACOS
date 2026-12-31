import SwiftUI

enum Theme {
    static let pink = Color(red: 0.93, green: 0.36, blue: 0.62)
    static let violet = Color(red: 0.56, green: 0.36, blue: 0.95)
    static let cyan = Color(red: 0.30, green: 0.78, blue: 0.95)
    static let green = Color(red: 0.36, green: 0.85, blue: 0.55)
    static let amber = Color(red: 0.98, green: 0.76, blue: 0.30)
    static let red = Color(red: 0.96, green: 0.36, blue: 0.40)
    static let card = Color.white.opacity(0.06)
    static let cardHover = Color.white.opacity(0.10)
    static let hairline = Color.white.opacity(0.08)
    static let accent = LinearGradient(colors: [pink, violet], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let backdrop = LinearGradient(colors: [Color(red: 0.10, green: 0.06, blue: 0.13), Color(red: 0.05, green: 0.04, blue: 0.08)],
                                         startPoint: .top, endPoint: .bottom)

    static func stateColor(_ s: String) -> Color {
        switch s {
        case "done", "completed", "granted", "ready": return green
        case "failed", "error", "denied", "crashed": return red
        case "paused", "not asked", "indexing": return amber
        case "stopped", "skipped": return .secondary
        default: return pink
        }
    }
}

/// NEXUS's orb: breathes when idle, swirls while thinking or working, pulses with speech.
/// Drawn from the clock rather than with `withAnimation(.repeatForever)`: started in onAppear, that also
/// catches the window's first layout, and the text around the orb then drifts back and forth forever.
struct Orb: View {
    var state: String
    var size: CGFloat = 34
    @State private var motion = Motion()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var active: Bool { state != "idle" && state != "" }

    /// How far the orb has turned and breathed; kept between frames so a speed change doesn't make it jump.
    private final class Motion {
        private var last: Date?
        private(set) var turn = 0.0     // 0…1, one full rotation
        private(set) var breath = 0.0   // 0…1, in and out

        func advance(to now: Date, active: Bool) {
            let dt = min(max(now.timeIntervalSince(last ?? now), 0), 0.1)
            last = now
            turn = (turn + dt / (active ? 2.2 : 9)).truncatingRemainder(dividingBy: 1)
            breath = (breath + dt / (active ? 1.1 : 5.2)).truncatingRemainder(dividingBy: 1)
        }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { timeline in
            let _ = motion.advance(to: timeline.date, active: active)
            orb(turn: motion.turn, breathe: (1 - cos(motion.breath * 2 * .pi)) / 2)
        }
        .frame(width: size, height: size)
        .accessibilityElement()
        .accessibilityLabel("NEXUS is \(state)")
    }

    private func orb(turn: Double, breathe: Double) -> some View {
        let small = active ? 0.86 : 0.93
        return ZStack {
            Circle()
                .fill(AngularGradient(colors: [Theme.pink, Theme.violet, Theme.cyan, Theme.pink], center: .center))
                .rotationEffect(.degrees(turn * 360))
                .blur(radius: size * 0.08)
            Circle()
                .fill(RadialGradient(colors: [.white.opacity(0.9), .white.opacity(0)], center: .init(x: 0.35, y: 0.3),
                                     startRadius: 0, endRadius: size * 0.45))
                .blendMode(.plusLighter)
                .opacity(0.55)
        }
        .frame(width: size, height: size)
        .scaleEffect(small + (1 - small) * breathe)
        .shadow(color: Theme.pink.opacity(active ? 0.7 : 0.35), radius: active ? size * 0.45 : size * 0.25)
    }
}

struct Card<Content: View>: View {
    var padding: CGFloat = 14
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.hairline))
    }
}

struct SectionLabel: View {
    var text: String
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 10, weight: .bold, design: .rounded))
            .tracking(1.2)
            .foregroundStyle(.tertiary)
    }
}

struct PillButton: View {
    var title: String
    var symbol: String? = nil
    var prominent = false
    var destructive = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol) }
                Text(title)
            }
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .padding(.horizontal, 14).padding(.vertical, 7)
            .background(
                Capsule().fill(destructive ? AnyShapeStyle(Theme.red.opacity(0.85))
                               : prominent ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Theme.card))
            )
            .foregroundStyle(prominent || destructive ? .white : .primary)
        }
        .buttonStyle(.plain)
    }
}
