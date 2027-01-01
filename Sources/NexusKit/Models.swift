import Foundation

public struct ChatMessage: Identifiable, Equatable {
    public enum Role: String { case user, assistant, proactive, system }
    public let id = UUID()
    public var role: Role
    public var text: String
    public var time: String
    public var steps: [String]
    public var ok: Bool

    public init(role: Role, text: String, time: String = "", steps: [String] = [], ok: Bool = true) {
        self.role = role; self.text = text; self.time = time; self.steps = steps; self.ok = ok
    }
}

public struct ToolStep: Identifiable, Equatable {
    public let id = UUID()
    public var tool: String
    public var summary: String
    public var phase: String  // started | completed | failed
}

public struct Approval: Identifiable, Equatable {
    public var id: String
    public var tool: String
    public var summary: String
    public var reason: String
    public var level: Int
    public var preview: String

    public init?(_ j: JSON) {
        guard let id = j["id"].string else { return nil }
        self.id = id
        tool = j["tool"].str
        summary = j["summary"].str
        reason = j["reason"].str
        level = j["level"].int ?? 2
        preview = j["preview"].str
    }
}

public struct AgentStep: Identifiable, Equatable {
    public var id: Int
    public var text: String
    public var state: String  // pending | running | done | failed | skipped
    public var result: String
}

public struct AgentLogEntry: Identifiable, Equatable {
    public var id: Int
    public var time: Date
    public var kind: String
    public var text: String
    public var ok: Bool?
}

public struct AgentRun: Identifiable, Equatable {
    public var id: String
    public var goal: String
    public var state: String  // planning | running | paused | done | failed | stopped
    public var steps: [AgentStep]
    public var log: [AgentLogEntry]
    public var report: String
    public var model: String
    public var created: Double

    public var isActive: Bool { ["planning", "running", "paused"].contains(state) }

    public init?(_ j: JSON) {
        guard let id = j["id"].string else { return nil }
        self.id = id
        goal = j["goal"].str
        state = j["state"].string ?? "planning"
        steps = j["steps"].array.enumerated().map { i, s in
            AgentStep(id: i, text: s["text"].str, state: s["state"].string ?? "pending", result: s["result"].str)
        }
        log = j["log"].array.enumerated().map { i, e in
            AgentLogEntry(id: i, time: Date(timeIntervalSince1970: e["t"].double ?? 0), kind: e["kind"].str,
                          text: e["text"].str, ok: e["ok"].bool)
        }
        report = j["report"].str
        model = j["model"].str
        created = j["created"].double ?? 0
    }
}

public struct MemoryItem: Identifiable, Equatable {
    public var id: Int
    public var title: String
    public var kind: String
    public var filename: String
    public var size: Int
    public var tags: [String]
    public var enabled: Bool
    public var status: String  // indexing | ready | error
    public var error: String
    public var chunks: Int

    public init?(_ j: JSON) {
        guard let id = j["id"].int else { return nil }
        self.id = id
        title = j["title"].str
        kind = j["kind"].str
        filename = j["filename"].str
        size = j["size"].int ?? 0
        tags = j["tags"].array.compactMap { $0.string }
        enabled = j["enabled"].bool ?? true
        status = j["status"].string ?? "ready"
        error = j["error"].str
        chunks = j["chunks"].int ?? 0
    }
}

public struct Fact: Identifiable, Equatable {
    public var id: Int
    public var kind: String
    public var content: String
    public var pinned: Bool
}

public struct Schedule: Identifiable, Equatable {
    public var id: String
    public var text: String
}

public struct Toast: Identifiable, Equatable {
    public let id = UUID()
    public var kind: String  // info | success | warning | error
    public var text: String
}

/// One part of NEXUS (model server, voice, memory…) and how it's doing.
public struct HealthItem: Identifiable, Equatable {
    public var id: String { name }
    public var name: String
    public var status: String  // ok | degraded | down | unknown
    public var detail: String
}

/// A request NEXUS worked through (the Activity section).
public struct TaskItem: Identifiable, Equatable {
    public var id: String
    public var goal: String
    public var state: String
    public var steps: Int
    public var error: String
    public var updated: String

    public init?(_ j: JSON) {
        guard let id = j["id"].string ?? j["id"].int.map(String.init) else { return nil }
        self.id = id
        goal = j["goal"].str
        state = j["state"].str
        steps = j["steps"].array.count
        error = j["error"].str
        updated = j["updated_at"].string ?? j["created_at"].str
    }
}

public struct TimerItem: Identifiable, Equatable {
    public var id: String
    public var label: String
    public var kind: String
    public var endsAt: Date

    public init?(_ j: JSON) {
        guard let id = j["id"].string ?? j["id"].int.map(String.init) else { return nil }
        self.id = id
        label = j["label"].string ?? "Timer"
        kind = j["kind"].str
        endsAt = Date(timeIntervalSince1970: (j["ends_at"].double ?? 0) / 1000)
    }
}

/// A phone paired with the NEXUS phone app.
public struct PhoneDevice: Identifiable, Equatable {
    public var id: String
    public var name: String
    public var paired: Date
    public var lastSeen: Date
    public var canApprove: Bool
    public var connected: Bool
}

/// A one-time pairing code and the link the phone opens (shown as a QR code).
public struct PairInfo: Equatable {
    public var link: String
    public var code: String
    public var expires: Date
}
