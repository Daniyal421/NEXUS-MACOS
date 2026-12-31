import Foundation
import Observation

/// Everything the app shows, kept in step with the NEXUS daemon. The daemon decides and enforces
/// everything (policy, approvals, what runs); this is only a view and a remote control.
@MainActor
@Observable
public final class NexusStore {
    // connection
    public private(set) var connected = false
    public private(set) var version = ""

    // assistant
    public private(set) var state = "idle"          // idle | listening | thinking | speaking | working …
    public private(set) var detail = ""
    public private(set) var mode = "normal"
    public private(set) var cuteEnabled = true
    public private(set) var model = ""
    /// What the assistant is called ("call yourself Friday" / `nexus --rename`).
    public private(set) var name = "NEXUS"
    public private(set) var voiceRunning = false
    public private(set) var micMuted = false
    public private(set) var heard = ""

    // Away mode and the phone app
    public private(set) var awayOn = false
    public private(set) var awaySteps: [String] = []
    public private(set) var phoneAppRunning = false

    // chat
    public private(set) var conversation: [ChatMessage] = []
    public private(set) var streaming = ""
    public private(set) var steps: [ToolStep] = []
    public private(set) var busy = false
    public private(set) var approval: Approval?
    public var toasts: [Toast] = []

    // agents
    public private(set) var agents: [AgentRun] = []
    public private(set) var schedules: [Schedule] = []
    public var activeAgent: AgentRun? { agents.first { $0.isActive } }

    // memory
    public private(set) var library: [MemoryItem] = []
    public private(set) var librarySearch: (query: String, items: [MemoryItem])?
    public private(set) var libraryText: (id: Int, text: String)?
    public private(set) var facts: [Fact] = []
    private var usedFiles: [String] = []

    // the HUD: live system numbers (sent only while it's open), voice levels and its switches
    public private(set) var sys = SystemStats()
    public private(set) var micLevel = 0.0
    public private(set) var ttsLevel = 0.0
    public private(set) var hudOnWake = true
    public private(set) var hudBoot = true
    public private(set) var hudSounds = true
    /// Goes up each time the wake word is heard / a reply finishes (the HUD watches these).
    public private(set) var wakeCount = 0
    public private(set) var replyCount = 0

    private let transport: NexusTransport

    public init(transport: NexusTransport = UnixSocketTransport()) {
        self.transport = transport
        transport.onMessage = { [weak self] msg in MainActor.assumeIsolated { self?.handle(msg) } }
        transport.onConnected = { [weak self] up in MainActor.assumeIsolated { self?.connected = up } }
    }

    public func start() { transport.start() }
    public func stop() { transport.stop() }

    // MARK: commands (the daemon applies its own rules to every one of these)

    public func send(_ cmd: String, _ extra: [String: JSON] = [:]) {
        var msg = extra
        msg["cmd"] = .string(cmd)
        transport.send(.object(msg))
    }

    public func submit(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        send("submit", ["text": .string(t)])
    }
    public func cancel() { send("cancel") }
    public func talk() { send("activate") }
    public func newConversation() { send("new") }
    public func toggleMode() { send("mode", ["name": "toggle"]) }
    public func setAway(_ on: Bool) { send("away", ["on": .bool(on)]) }
    public func setVoice(_ on: Bool) { send("voice", ["enabled": .bool(on)]) }
    public func answer(_ approval: Approval, allow: Bool) {
        send("approve", ["id": .string(approval.id), "approved": .bool(allow)])
        self.approval = nil
    }

    public func startAgent(_ goal: String) { send("agent", ["action": "start", "goal": .string(goal)]) }
    public func agent(_ action: String, _ id: String) { send("agent", ["action": .string(action), "id": .string(id)]) }

    public func addFiles(_ urls: [URL]) {
        send("library", ["action": "add", "paths": .array(urls.map { .string($0.path) })])
    }
    public func addNote(_ text: String) { send("library", ["action": "note", "text": .string(text)]) }
    public func library(_ action: String, id: Int, _ extra: [String: JSON] = [:]) {
        var m = extra
        m["action"] = .string(action)
        m["id"] = .number(Double(id))
        send("library", m)
    }
    public func searchLibrary(_ query: String) { send("library", ["action": "list", "query": .string(query)]) }
    public func loadFacts(query: String = "") { send("memories", ["action": "list", "query": .string(query)]) }
    public func fact(_ action: String, _ fact: Fact, query: String = "") {
        send("memories", ["action": .string(action), "id": .number(Double(fact.id)), "pinned": .bool(!fact.pinned), "query": .string(query)])
    }

    /// Tells the daemon the HUD is showing, so it streams system numbers (and stops when closed).
    public func hud(_ open: Bool) { send("hud", ["open": .bool(open)]) }
    /// key: "on_wake" | "boot" | "sounds"; saved in NEXUS's config.toml by the daemon.
    public func setHudPref(_ key: String, _ on: Bool) { send("hud_pref", ["key": .string(key), "on": .bool(on)]) }

    public func dismiss(_ toast: Toast) { toasts.removeAll { $0.id == toast.id } }

    // MARK: messages from the daemon

    public func handle(_ m: JSON) {
        switch m["t"].str {
        case "hello":
            version = m["version"].str
            awayOn = m["away"]["on"].bool ?? false
            awaySteps = m["away"]["steps"].array.compactMap { $0.string }
            phoneAppRunning = m["remote"]["running"].bool ?? false
            state = m["state"].string ?? "idle"
            mode = m["mode"].string ?? "normal"
            cuteEnabled = m["cuteEnabled"].bool ?? true
            model = m["model"].str
            name = m["name"].string ?? "NEXUS"
            voiceRunning = m["voiceRunning"].bool ?? false
            micMuted = m["micMuted"].bool ?? false
            conversation = m["conversation"].array.map {
                ChatMessage(role: $0["role"].str == "user" ? .user : .assistant, text: $0["text"].str, time: $0["time"].str)
            }
            approval = Approval(m["approval"])
            agents = m["agents"].array.compactMap(AgentRun.init)
            schedules = Self.schedules(m["agentSchedules"])
            library = m["library"].array.compactMap(MemoryItem.init)
            hudOnWake = m["hudOnWake"].bool ?? true
            hudBoot = m["hudBoot"].bool ?? true
            hudSounds = m["hudSounds"].bool ?? true
        case "sys":
            sys = SystemStats(m)
        case "level":
            micLevel = m["mic"].double ?? 0
            ttsLevel = m["tts"].double ?? 0
        case "wake":
            wakeCount += 1
        case "hud_prefs":
            hudOnWake = m["hudOnWake"].bool ?? hudOnWake
            hudBoot = m["hudBoot"].bool ?? hudBoot
            hudSounds = m["hudSounds"].bool ?? hudSounds
        case "state":
            state = m["state"].string ?? "idle"
            detail = m["detail"].str
        case "mode":
            mode = m["mode"].string ?? mode
        case "name":
            name = m["name"].string ?? name
        case "voice":
            voiceRunning = m["running"].bool ?? voiceRunning
        case "mic":
            micMuted = m["muted"].bool ?? micMuted
        case "heard":
            heard = m["text"].str
        case "user":
            conversation.append(ChatMessage(role: .user, text: m["text"].str, time: m["time"].str))
            streaming = ""
            steps = []
            busy = true
        case "chunk":
            streaming += m["text"].str
        case "retract":
            streaming = ""
        case "tool":
            let tool = m["tool"].str, phase = m["phase"].str, summary = m["summary"].str
            if phase == "started" {
                steps.append(ToolStep(tool: tool, summary: summary, phase: phase))
            } else if let i = steps.lastIndex(where: { $0.tool == tool && $0.phase == "started" }) {
                steps[i].phase = phase
                steps[i].summary = summary
            } else {
                steps.append(ToolStep(tool: tool, summary: summary, phase: phase))
            }
        case "reply":
            let text = m["text"].string ?? streaming
            var done = steps.filter { $0.phase != "started" }.map { ($0.phase == "completed" ? "✓ " : "✗ ") + $0.summary }
            if !usedFiles.isEmpty { done.append("📎 Used from memory: " + usedFiles.joined(separator: " · ")) }
            usedFiles = []
            if !text.isEmpty {
                conversation.append(ChatMessage(role: .assistant, text: text, time: m["time"].str, steps: done, ok: m["ok"].bool ?? true))
            }
            streaming = ""
            steps = []
            busy = false
            replyCount += 1
        case "proactive":
            conversation.append(ChatMessage(role: .proactive, text: m["text"].str, time: m["time"].str))
        case "approval":
            approval = Approval(m)
        case "approval_done":
            if approval?.id == m["id"].str { approval = nil }
        case "toast":
            let t = Toast(kind: m["kind"].string ?? "info", text: m["text"].str)
            toasts.append(t)
            if toasts.count > 4 { toasts.removeFirst(toasts.count - 4) }
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(t.kind == "error" ? 8 : 5))
                self?.dismiss(t)
            }
        case "agent":
            if let run = AgentRun(m["run"]) { merge(run) }
        case "agents":
            agents = m["runs"].array.compactMap(AgentRun.init)
        case "agent_schedules":
            schedules = Self.schedules(m["items"])
        case "away":
            awayOn = m["on"].bool ?? false
            awaySteps = m["steps"].array.compactMap { $0.string }
        case "remote":
            phoneAppRunning = m["running"].bool ?? false
        case "library":
            library = m["items"].array.compactMap(MemoryItem.init)
        case "library_search":
            librarySearch = (m["query"].str, m["items"].array.compactMap(MemoryItem.init))
        case "library_text":
            libraryText = (m["id"].int ?? 0, m["text"].str)
        case "library_used":
            usedFiles = m["items"].array.compactMap { $0.string }
        case "memories":
            facts = m["items"].array.compactMap { f in
                f["id"].int.map { Fact(id: $0, kind: f["kind"].str, content: f["content"].str, pinned: f["pinned"].bool ?? false) }
            }
        default:
            break
        }
    }

    private func merge(_ run: AgentRun) {
        var list = agents.filter { $0.id != run.id }
        list.append(run)
        list.sort { $0.created > $1.created }
        agents = Array(list.prefix(10))
    }

    private static func schedules(_ j: JSON) -> [Schedule] {
        j.array.compactMap { s in s["id"].string.map { Schedule(id: $0, text: s["text"].str) } }
    }
}
