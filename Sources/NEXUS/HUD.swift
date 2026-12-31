import AppKit
import NexusKit
import Observation
import SwiftUI

// The HUD: ⌥Space opens it fullscreen (core, system gauges, agents, chat and memory); the wake word
// and NEXUS coming online float the core over the screen without taking the keyboard. Original
// artwork in the Mac's accent colour; no film or game logos, voices or art.

enum Hud {
    static var accent: Color { Color(nsColor: .controlAccentColor) }
    static let backdrop = Color(red: 0.016, green: 0.024, blue: 0.035).opacity(0.9)
    static let panel = Color(red: 0.012, green: 0.02, blue: 0.03).opacity(0.8)
    static let text = Color(red: 0.92, green: 0.96, blue: 1.0)
    static let dim = Color(red: 0.92, green: 0.96, blue: 1.0).opacity(0.5)
    static let amber = Color(red: 1.0, green: 0.70, blue: 0.25)
    static func font(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

enum CoreState {
    case offline, approval, error, speaking, listening, thinking, idle

    var title: String {
        switch self {
        case .offline: return "OFFLINE"
        case .approval: return "AWAITING AUTHORISATION"
        case .error: return "FAULT"
        case .speaking: return "SPEAKING"
        case .listening: return "LISTENING"
        case .thinking: return "PROCESSING"
        case .idle: return "STANDING BY"
        }
    }
    var speed: Double {
        switch self {
        case .offline: return 0.15
        case .idle: return 0.5
        case .listening: return 1.2
        case .thinking: return 3.2
        case .speaking: return 1.6
        case .approval: return 0.9
        case .error: return 0.4
        }
    }
    var tint: Color {
        switch self {
        case .approval: return Hud.amber
        case .error: return Theme.red
        case .offline: return Hud.dim
        default: return Hud.accent
        }
    }
}

extension NexusStore {
    var coreState: CoreState {
        if !connected { return .offline }
        if approval != nil { return .approval }
        switch state {
        case "error": return .error
        case "speaking": return .speaking
        case "listening", "transcribing": return .listening
        case "idle", "": return busy ? .thinking : .idle
        default: return .thinking
        }
    }

    /// What the HUD shows under the core: what you said, the reply as it streams, or the live step.
    var hudCaption: String {
        if coreState == .listening, !heard.isEmpty { return "“\(heard)”" }
        if !streaming.isEmpty { return String(streaming.suffix(220)) }
        if busy { return detail.isEmpty ? (steps.last?.summary ?? "Working…") : detail }
        if let last = conversation.last, last.role != .user { return String(last.text.prefix(220)) }
        return connected ? "Say “\(name.lowercased())” or type" : "NEXUS isn’t running"
    }
}

/// Keeps the rings turning smoothly when the speed changes (a reference type so the Canvas can
/// advance it while drawing).
final class PhaseClock {
    var phase = 0.0
    var level = 0.0
    private var last: Double?

    func tick(_ t: Double, speed: Double, target: Double) {
        let dt = min(last.map { t - $0 } ?? 0, 0.05)
        last = t
        phase = (phase + dt * 12 * speed).truncatingRemainder(dividingBy: 36000)
        level += (min(1, max(0, target)) - level) * 0.22
    }
}

// MARK: - the core

struct ReactorView: View {
    @Environment(NexusStore.self) private var store
    var boot: Double = 1
    @State private var clock = PhaseClock()

    var body: some View {
        let st = store.coreState
        let tint = st.tint
        let calm = st == .idle || st == .offline
        TimelineView(.animation(minimumInterval: calm ? 1.0 / 30 : 1.0 / 60)) { timeline in
            Canvas { ctx, size in
                let target = st == .speaking ? store.ttsLevel : st == .listening ? store.micLevel * 1.6 : 0
                clock.tick(timeline.date.timeIntervalSinceReferenceDate, speed: st.speed, target: target)
                Self.draw(ctx, size: size, tint: tint, phase: clock.phase, level: clock.level)
            }
        }
        .overlay {
            Text(store.name.uppercased())
                .font(.system(size: 22, weight: .heavy, design: .monospaced))
                .tracking(4)
                .foregroundStyle(.white)
                .shadow(color: tint.opacity(0.8), radius: 10)
        }
        .opacity(boot)
        .scaleEffect(0.85 + 0.15 * boot)
        .aspectRatio(1, contentMode: .fit)
    }

    private static func point(_ c: CGPoint, _ r: Double, _ deg: Double) -> CGPoint {
        let a = deg * .pi / 180
        return CGPoint(x: c.x + r * cos(a), y: c.y + r * sin(a))
    }

    private static func arc(_ c: CGPoint, _ r: Double, _ from: Double, _ to: Double) -> Path {
        var p = Path()
        p.addArc(center: c, radius: r, startAngle: .degrees(from), endAngle: .degrees(to), clockwise: false)
        return p
    }

    static func draw(_ ctx: GraphicsContext, size: CGSize, tint: Color, phase: Double, level: Double) {
        let c = CGPoint(x: size.width / 2, y: size.height / 2)
        let R = Double(min(size.width, size.height)) / 2
        let breath = 0.5 + 0.5 * sin(phase * 0.02)

        // glow
        ctx.fill(Path(ellipseIn: CGRect(x: c.x - R * 0.8, y: c.y - R * 0.8, width: R * 1.6, height: R * 1.6)),
                 with: .radialGradient(Gradient(colors: [tint.opacity(0.28 + 0.2 * level), .clear]),
                                       center: c, startRadius: 0, endRadius: R * 0.8))
        // hairline
        ctx.stroke(Path(ellipseIn: CGRect(x: c.x - R * 0.98, y: c.y - R * 0.98, width: R * 1.96, height: R * 1.96)),
                   with: .color(tint.opacity(0.22)), lineWidth: 1)
        // 120 ticks, slowly turning
        var ticks = Path()
        for i in 0..<120 {
            let a = Double(i) * 3 + phase * 0.15
            ticks.move(to: point(c, R * 0.9, a))
            ticks.addLine(to: point(c, R * (i % 10 == 0 ? 0.965 : 0.93), a))
        }
        ctx.stroke(ticks, with: .color(tint.opacity(0.5)), lineWidth: 1)
        // three bright arcs
        let a1 = phase * 0.6
        for (from, to) in [(8.0, 92.0), (128.0, 212.0), (248.0, 332.0)] {
            ctx.stroke(arc(c, R * 0.84, from + a1, to + a1), with: .color(tint.opacity(0.85)),
                       style: StrokeStyle(lineWidth: 3, lineCap: .butt))
        }
        // dashed ring, the other way
        var dashes = Path()
        let a2 = -phase * 1.1
        for i in 0..<48 {
            let a = Double(i) * 7.5 + a2
            dashes.addArc(center: c, radius: R * 0.74, startAngle: .degrees(a), endAngle: .degrees(a + 3.5), clockwise: false)
            dashes.closeSubpath()
        }
        ctx.stroke(dashes, with: .color(tint.opacity(0.55)), lineWidth: 6)
        // data ring with two fast markers
        ctx.stroke(Path(ellipseIn: CGRect(x: c.x - R * 0.66, y: c.y - R * 0.66, width: R * 1.32, height: R * 1.32)),
                   with: .color(tint.opacity(0.25)), lineWidth: 1)
        let a3 = phase * 2.2
        ctx.stroke(arc(c, R * 0.66, a3, a3 + 18), with: .color(tint), lineWidth: 2)
        ctx.stroke(arc(c, R * 0.66, a3 + 180, a3 + 230), with: .color(tint.opacity(0.7)), lineWidth: 2)
        // 72 voice bars
        var bars = Path()
        for i in 0..<72 {
            let x = Double(i)
            let wob = abs(sin(x * 0.93 + phase * 0.11)) * 0.65 + abs(sin(x * 0.37 - phase * 0.07)) * 0.35
            let len = 3 + R * 0.17 * level * wob
            let a = x * 5
            bars.move(to: point(c, R * 0.6, a))
            bars.addLine(to: point(c, R * 0.6 - len, a))
        }
        ctx.stroke(bars, with: .color(tint.opacity(0.45 + 0.5 * level)), lineWidth: 3)
        // inner ring and core
        ctx.stroke(Path(ellipseIn: CGRect(x: c.x - R * 0.4, y: c.y - R * 0.4, width: R * 0.8, height: R * 0.8)),
                   with: .color(tint.opacity(0.6)), lineWidth: 1.5)
        let core = R * 0.37 * (0.92 + 0.06 * breath + 0.12 * level)
        ctx.fill(Path(ellipseIn: CGRect(x: c.x - core, y: c.y - core, width: core * 2, height: core * 2)),
                 with: .radialGradient(Gradient(colors: [.white.opacity(0.85), tint.opacity(0.75), tint.opacity(0.18), .clear]),
                                       center: c, startRadius: 0, endRadius: core))
    }
}

// MARK: - pieces

struct CornerBrackets: Shape {
    func path(in r: CGRect) -> Path {
        let l: CGFloat = 14
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY + l)); p.addLine(to: CGPoint(x: r.minX, y: r.minY)); p.addLine(to: CGPoint(x: r.minX + l, y: r.minY))
        p.move(to: CGPoint(x: r.maxX - l, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY + l))
        p.move(to: CGPoint(x: r.maxX, y: r.maxY - l)); p.addLine(to: CGPoint(x: r.maxX, y: r.maxY)); p.addLine(to: CGPoint(x: r.maxX - l, y: r.maxY))
        p.move(to: CGPoint(x: r.minX + l, y: r.maxY)); p.addLine(to: CGPoint(x: r.minX, y: r.maxY)); p.addLine(to: CGPoint(x: r.minX, y: r.maxY - l))
        return p
    }
}

struct HudFrame<Content: View>: View {
    let title: String
    let tag: String
    let line: Color
    let content: Content

    init(_ title: String, tag: String = "", line: Color = Hud.accent, @ViewBuilder content: () -> Content) {
        self.title = title
        self.tag = tag
        self.line = line
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Rectangle().fill(line).frame(width: 6, height: 6)
                Text(title.uppercased()).font(Hud.font(11)).tracking(2.4).foregroundStyle(Hud.text)
                Spacer()
                Text(tag).font(Hud.font(9, .regular)).tracking(1.6).foregroundStyle(Hud.dim)
            }
            Rectangle().fill(line.opacity(0.2)).frame(height: 1)
            content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(14)
        .background(Hud.panel)
        .overlay(Rectangle().stroke(line.opacity(0.2), lineWidth: 1))
        .overlay(CornerBrackets().stroke(line, lineWidth: 2))
    }
}

struct GaugeView: View {
    let label: String
    let value: Double
    let text: String
    let sub: String
    var tint: Color?

    private var color: Color { tint ?? (value > 0.9 ? Theme.red : value > 0.75 ? Hud.amber : Hud.accent) }

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                Circle().trim(from: 0, to: 0.75)
                    .stroke(Hud.accent.opacity(0.2), style: StrokeStyle(lineWidth: 4))
                    .rotationEffect(.degrees(135))
                Circle().trim(from: 0, to: 0.75 * min(1, max(0, value)))
                    .stroke(color, style: StrokeStyle(lineWidth: 4))
                    .rotationEffect(.degrees(135))
                    .animation(.easeOut(duration: 0.26), value: value)
                VStack(spacing: 1) {
                    Text(text).font(Hud.font(15)).foregroundStyle(Hud.text)
                    Text(label).font(Hud.font(8)).tracking(1.6).foregroundStyle(color)
                }
            }
            .frame(width: 70, height: 70)
            Text(sub).font(Hud.font(9, .regular)).foregroundStyle(Hud.dim).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }
}

struct SystemsView: View {
    let sys: SystemStats

    private func rate(_ kbs: Double?) -> String {
        guard let k = kbs else { return "--" }
        return k >= 1024 ? String(format: "%.1fM/s", k / 1024) : "\(Int(k))K/s"
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 0) {
                GaugeView(label: "CPU", value: (sys.cpu ?? 0) / 100, text: sys.cpu.map { "\(Int($0))%" } ?? "--",
                          sub: sys.temp.map { "\(Int($0))°C" } ?? "")
                GaugeView(label: "RAM", value: (sys.memPct ?? 0) / 100, text: sys.memPct.map { "\(Int($0))%" } ?? "--",
                          sub: sys.memUsedGB.map { String(format: "%.1f/%.0fG", $0, sys.memTotalGB ?? 0) } ?? "")
                GaugeView(label: sys.charging ? "CHG" : "BAT", value: Double(sys.batteryPct ?? 0) / 100,
                          text: sys.batteryPct.map { "\($0)%" } ?? "AC", sub: sys.watts.map { String(format: "%.1fW", $0) } ?? "",
                          tint: sys.batteryPct.map { $0 <= 15 ? Theme.red : $0 <= 30 ? Hud.amber : Theme.green })
            }
            Rectangle().fill(Hud.accent.opacity(0.2)).frame(height: 1)
            HStack {
                stat("NET ↓", rate(sys.downKBs))
                stat("↑", rate(sys.upKBs))
                stat("LOAD", sys.load.map { String(format: "%.2f", $0) } ?? "--")
            }
        }
    }

    private func stat(_ k: String, _ v: String) -> some View {
        HStack(spacing: 6) {
            Text(k).font(Hud.font(10, .regular)).foregroundStyle(Hud.dim)
            Text(v).font(Hud.font(11)).foregroundStyle(Hud.text)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct HudButton: View {
    let label: String
    var lit = false
    var danger = false
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        let c = danger ? Theme.red : Hud.accent
        Button(action: { HudSound.play("listen"); action() }) {
            Text(label).font(Hud.font(10)).tracking(1.6).foregroundStyle(Hud.text)
                .padding(.horizontal, 12).frame(height: 30)
                .background(c.opacity(hover || lit ? 0.14 : 0.04))
                .overlay(Rectangle().stroke(hover || lit ? c : c.opacity(0.4), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

/// The core, the state, the caption, and (in the full HUD) the controls.
struct HudCentre: View {
    @Environment(NexusStore.self) private var store
    var interactive = true
    var boot: Double = 1
    var booting = false

    var body: some View {
        let st = store.coreState
        VStack(spacing: 14) {
            ReactorView(boot: boot)
            Text(booting ? "SYSTEMS ONLINE" : st.title)
                .font(Hud.font(20)).tracking(5).foregroundStyle(st.tint)
            if booting {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(Array(bootLines.enumerated()), id: \.offset) { i, line in
                        Text(line).font(Hud.font(12, .regular)).tracking(1.5)
                            .foregroundStyle(i == 0 ? Hud.accent : Hud.text)
                            .opacity(boot > Double(i) / 7 ? 1 : 0)
                    }
                }
            } else {
                Text(store.hudCaption)
                    .font(.system(size: 14, design: .monospaced)).foregroundStyle(Hud.text.opacity(0.86))
                    .multilineTextAlignment(.center).lineLimit(3).frame(maxWidth: 720)
            }
            if interactive && !booting {
                HStack(spacing: 10) {
                    HudButton(label: store.voiceRunning ? "MIC ON" : "MIC OFF", lit: store.voiceRunning) { store.setVoice(!store.voiceRunning) }
                    HudButton(label: "TALK") { store.talk() }
                    if store.busy { HudButton(label: "STOP", danger: true) { store.cancel() } }
                    if store.cuteEnabled { HudButton(label: store.mode.uppercased()) { store.toggleMode() } }
                    HudButton(label: "NEW") { store.newConversation() }
                }
            }
        }
    }

    private var bootLines: [String] {
        func row(_ k: String, _ v: String) -> String { (k + " ").padding(toLength: 14, withPad: ".", startingAt: 0) + " " + v }
        return [row("CORE", "ONLINE"), row("VOICE", store.voiceRunning ? "LISTENING" : "STANDBY"),
                row("MODEL", store.model.isEmpty ? "--" : store.model.uppercased()), row("MEMORY", "\(store.library.count) ITEMS"),
                row("AGENTS", "\(store.agents.filter { $0.isActive }.count) ACTIVE"), row("LINK", store.phoneAppRunning ? "TAILNET" : "LOCAL")]
    }
}

// MARK: - the fullscreen HUD

struct HUDView: View {
    @Environment(NexusStore.self) private var store
    let close: () -> Void
    @State private var tab = 0

    var body: some View {
        GeometryReader { geo in
            let m = max(18, geo.size.width * 0.0146)
            let colW = min(520, (geo.size.width - m * 2) * 0.27)
            ZStack {
                backdrop(geo.size)
                VStack(spacing: m * 0.8) {
                    topBar
                    HStack(alignment: .top, spacing: m) {
                        VStack(spacing: m * 0.7) {
                            HudFrame("Systems", tag: store.sys.uptime.map { "UP \($0 / 3600)H" } ?? "") { SystemsView(sys: store.sys) }
                                .frame(height: 190)
                            HudFrame("Agents", tag: "\(store.agents.filter { $0.isActive }.count) ACTIVE") { AgentsView() }
                        }
                        .frame(width: colW)
                        HudCentre().frame(maxWidth: .infinity).padding(.top, m)
                        HudFrame(tab == 0 ? "Comms" : "Memory", tag: tab == 0 ? "\(store.conversation.count) MSG" : "\(store.library.count) ITEMS") {
                            VStack(spacing: 8) {
                                HStack(spacing: 6) {
                                    tabButton("CHAT", 0)
                                    tabButton("MEMORY", 1)
                                    Spacer()
                                }
                                if tab == 0 { ChatView() } else { MemoryView() }
                            }
                        }
                        .frame(width: colW)
                    }
                }
                .padding(m)
                if let approval = store.approval {
                    HudFrame("Authorisation required", tag: "LEVEL \(approval.level)", line: Hud.amber) {
                        ApprovalCard(approval: approval)
                    }
                    .frame(width: min(540, geo.size.width * 0.36), height: 320)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func tabButton(_ title: String, _ i: Int) -> some View {
        Button { tab = i } label: {
            Text(title).font(Hud.font(10)).tracking(1.6)
                .foregroundStyle(tab == i ? Hud.text : Hud.dim)
                .padding(.horizontal, 9).frame(height: 24)
                .background(tab == i ? Hud.accent.opacity(0.18) : .clear)
                .overlay(Rectangle().stroke(tab == i ? Hud.accent : Hud.accent.opacity(0.2), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func backdrop(_ size: CGSize) -> some View {
        ZStack {
            Hud.backdrop
            RadialGradient(colors: [Hud.accent.opacity(0.10), Hud.accent.opacity(0.025), .black.opacity(0.5)],
                           center: UnitPoint(x: 0.5, y: 0.46), startRadius: 0, endRadius: size.width * 0.62)
            Canvas { ctx, sz in
                var dots = Path()
                for x in stride(from: 16.0, to: sz.width, by: 32) {
                    for y in stride(from: 16.0, to: sz.height, by: 32) { dots.addRect(CGRect(x: x, y: y, width: 1.2, height: 1.2)) }
                }
                ctx.fill(dots, with: .color(Hud.accent.opacity(0.10)))
            }
        }
        .ignoresSafeArea()
    }

    private var topBar: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 10) {
                    Circle().fill(store.connected ? Theme.green : Theme.red).frame(width: 8, height: 8)
                    Text("\(store.name.uppercased())  //  \(store.connected ? "ONLINE" : "OFFLINE")")
                        .font(Hud.font(15)).tracking(2.4).foregroundStyle(Hud.text)
                }
                Text("MODEL \(store.model.isEmpty ? "--" : store.model.uppercased())   ·   VOICE \(store.voiceRunning ? "ON" : "OFF")   ·   MODE \(store.mode.uppercased())")
                    .font(Hud.font(10, .regular)).tracking(1.6).foregroundStyle(Hud.dim)
            }
            Spacer()
            TimelineView(.periodic(from: .now, by: 1)) { tl in
                VStack(spacing: 2) {
                    Text(tl.date, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
                        .font(.system(size: 38, weight: .light, design: .monospaced)).foregroundStyle(Hud.text)
                    Text(tl.date.formatted(.dateTime.weekday(.wide).day().month(.wide).year()).uppercased())
                        .font(Hud.font(10, .regular)).tracking(2.4).foregroundStyle(Hud.dim)
                }
            }
            Spacer()
            HudButton(label: "✕  ESC") { close() }
        }
        .frame(height: 66)
        .overlay(alignment: .bottom) {
            LinearGradient(colors: [Hud.accent.opacity(0.04), Hud.accent.opacity(0.55), Hud.accent.opacity(0.04)],
                           startPoint: .leading, endPoint: .trailing).frame(height: 1)
        }
    }
}

/// The see-through version: just the core and what it's hearing or saying.
struct HUDOverlayView: View {
    var booting: Bool
    @State private var boot = 0.0

    var body: some View {
        HudCentre(interactive: false, boot: booting ? boot : 1, booting: booting)
            .padding(30)
            .preferredColorScheme(.dark)
            .onAppear {
                if booting { withAnimation(.easeInOut(duration: 2.6)) { boot = 1 } }
            }
    }
}

// MARK: - sounds

@MainActor
enum HudSound {
    static weak var store: NexusStore?
    private static var playing: NSSound?
    private static var last = Date.distantPast

    static func play(_ name: String) {
        guard store?.hudSounds ?? true, Date().timeIntervalSince(last) > 0.12,
              let url = Bundle.main.url(forResource: name, withExtension: "wav", subdirectory: "sounds") else { return }
        last = Date()
        playing = NSSound(contentsOf: url, byReference: true)
        playing?.play()
    }
}

// MARK: - the windows

final class HUDPanel: NSPanel {
    var keyable = true
    override var canBecomeKey: Bool { keyable }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class HUDController {
    enum Mode { case closed, full, overlay }
    /// For the menu-bar menu (SwiftUI's delegate adaptor hides the AppDelegate from NSApp.delegate).
    static weak var shared: HUDController?

    private let store: NexusStore
    private let daemon: DaemonController
    private var panel: HUDPanel?
    private(set) var mode: Mode = .closed
    private var keyMonitor: Any?
    private var resignObserver: Any?
    private var hide: DispatchWorkItem?
    private var seenWake = 0
    private var seenReply = 0
    private var booted = false
    private var booting = false

    init(store: NexusStore, daemon: DaemonController) {
        self.store = store
        self.daemon = daemon
        HudSound.store = store
        watch()
    }

    func toggle() { mode == .full ? close() : openFull() }

    func openFull() {
        if mode == .full { return }
        teardown()
        guard let screen = NSScreen.main else { return }
        let p = makePanel(screen.frame, activating: true)
        p.contentView = NSHostingView(rootView: HUDView(close: { [weak self] in self?.close() })
            .environment(store).environment(daemon))
        panel = p
        mode = .full
        HudSound.play("open")
        p.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        store.hud(true)
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            if e.keyCode == 53 { self?.close(); return nil }   // Esc
            return e
        }
        resignObserver = NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification,
                                                                object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if self?.mode == .full { self?.close() } }
        }
    }

    func float(boot: Bool) {
        if mode == .full || (!store.connected && !boot) { return }
        if mode == .closed {
            guard let screen = NSScreen.main else { return }
            let size = CGSize(width: min(760, screen.frame.width * 0.5), height: min(940, screen.frame.height * 0.85))
            let frame = CGRect(x: screen.frame.midX - size.width / 2, y: screen.frame.midY - size.height / 2,
                               width: size.width, height: size.height)
            let p = makePanel(frame, activating: false)
            p.contentView = NSHostingView(rootView: HUDOverlayView(booting: boot).environment(store))
            p.ignoresMouseEvents = true      // see-through: clicks and typing stay where they were
            p.orderFrontRegardless()
            panel = p
            mode = .overlay
            booting = boot
            HudSound.play(boot ? "boot" : "listen")
        }
        scheduleHide(after: boot ? 4.0 : 6.0)
    }

    func close() {
        let wasFull = mode == .full
        teardown()
        if wasFull { store.hud(false) }
    }

    private func teardown() {
        hide?.cancel()
        panel?.orderOut(nil)
        panel = nil
        mode = .closed
        booting = false
        if let k = keyMonitor { NSEvent.removeMonitor(k); keyMonitor = nil }
        if let r = resignObserver { NotificationCenter.default.removeObserver(r); resignObserver = nil }
    }

    private func makePanel(_ frame: CGRect, activating: Bool) -> HUDPanel {
        let style: NSWindow.StyleMask = activating ? [.borderless] : [.borderless, .nonactivatingPanel]
        let p = HUDPanel(contentRect: frame, styleMask: style, backing: .buffered, defer: false)
        p.keyable = activating
        p.level = .statusBar
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.isReleasedWhenClosed = false
        return p
    }

    /// The overlay fades once nothing is happening; an approval keeps it up (answer it in the HUD
    /// or the window: ⌥Space).
    private func scheduleHide(after seconds: Double) {
        hide?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.mode == .overlay else { return }
            let quiet = !self.store.busy && self.store.approval == nil && self.store.streaming.isEmpty
                && self.store.coreState != .listening && self.store.coreState != .speaking
            if quiet || self.booting { self.close() } else { self.scheduleHide(after: 2) }
        }
        hide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    private func watch() {
        withObservationTracking {
            _ = store.wakeCount
            _ = store.replyCount
            _ = store.connected
            _ = store.state
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.changed()
                self?.watch()
            }
        }
    }

    private func changed() {
        if store.wakeCount != seenWake {
            seenWake = store.wakeCount
            if store.hudOnWake { float(boot: false) }
        }
        if store.replyCount != seenReply {
            seenReply = store.replyCount
            if mode != .closed { HudSound.play(store.conversation.last?.ok == false ? "error" : "done") }
        }
        if store.connected && !booted {
            booted = true
            // hello carries the HUD switches, so decide just after it arrives
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in
                guard let self, self.store.hudBoot else { return }
                self.float(boot: true)
            }
        }
    }
}
