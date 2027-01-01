import XCTest
@testable import NexusKit

final class FakeTransport: NexusTransport {
    var onMessage: ((JSON) -> Void)?
    var onConnected: ((Bool) -> Void)?
    var sent: [JSON] = []
    func start() { onConnected?(true) }
    func send(_ message: JSON) { sent.append(message) }
    func stop() {}
}

final class LineBufferTests: XCTestCase {
    func testSplitsLinesAcrossChunks() {
        var b = LineBuffer()
        XCTAssertEqual(b.append(Data("{\"t\":\"a\"}\n{\"t\":".utf8)).count, 1)
        let rest = b.append(Data("\"b\"}\n\n".utf8))
        XCTAssertEqual(rest.count, 1)
        XCTAssertEqual(JSON.parse(rest[0])?["t"].string, "b")
    }

    func testBoolsStayBools() {
        let j = JSON.parse(Data("{\"ok\":true,\"n\":1}".utf8))!
        XCTAssertEqual(j["ok"].bool, true)
        XCTAssertEqual(j["n"].int, 1)
        XCTAssertNil(j["n"].bool)
    }
}

@MainActor
final class StoreTests: XCTestCase {
    func testHelloAgentsLibraryAndReply() {
        let t = FakeTransport()
        let store = NexusStore(transport: t)
        store.handle([
            "t": "hello", "state": "idle", "mode": "normal", "version": "0.1", "name": "Friday",
            "conversation": [["role": "user", "text": "hi", "time": "10:00"]],
            "agents": [["id": "a1", "goal": "tidy downloads", "state": "running", "created": 5,
                        "steps": [["text": "List files", "state": "done", "result": "12 files"]],
                        "log": [["t": 1, "kind": "action", "text": "list_directory"]], "report": "", "model": "m"]],
            "library": [["id": 3, "title": "Lease", "kind": "pdf", "size": 1000, "tags": ["home"], "enabled": true,
                         "status": "ready", "chunks": 4]],
        ])
        XCTAssertEqual(store.conversation.count, 1)
        XCTAssertEqual(store.name, "Friday")
        store.handle(["t": "name", "name": "Jarvis", "wakeWord": "jarvis"])
        XCTAssertEqual(store.name, "Jarvis")
        XCTAssertEqual(store.activeAgent?.goal, "tidy downloads")
        XCTAssertEqual(store.library.first?.tags, ["home"])

        store.handle(["t": "user", "text": "notice period?", "time": "10:01"])
        store.handle(["t": "tool", "tool": "memory_library", "phase": "started", "summary": "search"])
        store.handle(["t": "tool", "tool": "memory_library", "phase": "completed", "summary": "searched memory"])
        store.handle(["t": "library_used", "items": ["Lease, page 3"]])
        store.handle(["t": "chunk", "text": "Two months."])
        store.handle(["t": "reply", "text": "Two months, Sir.", "ok": true, "time": "10:01"])
        let last = store.conversation.last!
        XCTAssertEqual(last.text, "Two months, Sir.")
        XCTAssertEqual(last.steps, ["✓ searched memory", "📎 Used from memory: Lease, page 3"])
        XCTAssertFalse(store.busy)
        XCTAssertEqual(store.streaming, "")
    }

    func testApprovalAndAgentUpdates() {
        let t = FakeTransport()
        let store = NexusStore(transport: t)
        store.handle(["t": "approval", "id": "x1", "tool": "delete_path", "summary": "delete old.txt", "reason": "Deleting files: …", "level": 3])
        XCTAssertEqual(store.approval?.tool, "delete_path")
        store.answer(store.approval!, allow: false)
        XCTAssertNil(store.approval)
        XCTAssertEqual(t.sent.last?["cmd"].string, "approve")
        XCTAssertEqual(t.sent.last?["approved"].bool, false)

        store.handle(["t": "agent", "run": ["id": "r1", "goal": "g", "state": "running", "created": 1, "steps": [], "log": []]])
        store.handle(["t": "agent", "run": ["id": "r1", "goal": "g", "state": "done", "created": 1, "steps": [], "log": [], "report": "Done."]])
        XCTAssertEqual(store.agents.count, 1)
        XCTAssertEqual(store.agents[0].report, "Done.")
        XCTAssertNil(store.activeAgent)
    }

    func testCommandsAreWellFormed() {
        let t = FakeTransport()
        let store = NexusStore(transport: t)
        store.submit("  hello  ")
        store.startAgent("research keyboards")
        store.addFiles([URL(fileURLWithPath: "/Users/me/a.pdf")])
        XCTAssertEqual(t.sent[0]["text"].string, "hello")
        XCTAssertEqual(t.sent[1]["action"].string, "start")
        XCTAssertEqual(t.sent[2]["paths"].array.first?.string, "/Users/me/a.pdf")
        store.submit("   ")
        XCTAssertEqual(t.sent.count, 3)
    }

    func testAwayMode() {
        let t = FakeTransport()
        let store = NexusStore(transport: t)
        store.handle(["t": "hello", "state": "idle", "away": ["on": false], "remote": ["running": true]])
        XCTAssertFalse(store.awayOn)
        XCTAssertTrue(store.phoneAppRunning)
        store.setAway(true)
        XCTAssertEqual(t.sent.last?["cmd"].string, "away")
        XCTAssertEqual(t.sent.last?["on"].bool, true)
        store.handle(["t": "away", "on": true, "steps": ["screen off", "power-saver profile"]])
        XCTAssertTrue(store.awayOn)
        XCTAssertEqual(store.awaySteps, ["screen off", "power-saver profile"])
    }

    func testActivityModelsAndPhone() {
        let t = FakeTransport()
        let store = NexusStore(transport: t)
        store.handle([
            "t": "hello", "state": "idle", "wakeWord": "friday", "voice": "sleep",
            "health": [["name": "ollama", "status": "ok", "detail": "3 models"]],
            "tasks": [["id": "t1", "goal": "weather", "state": "completed", "steps": [["x": 1]]]],
            "timers": [["id": "tm", "label": "Tea", "kind": "timer", "ends_at": 4_000_000_000_000, "seconds": 60]],
            "remote": ["enabled": true, "running": true, "url": "https://mac.ts.net/", "connected": ["d1"],
                       "devices": [["id": "d1", "name": "iPhone", "paired": 1000, "lastSeen": 2000, "canApprove": true]]],
        ])
        XCTAssertEqual(store.wakeWord, "friday")
        XCTAssertEqual(store.health.first?.status, "ok")
        XCTAssertEqual(store.tasks.first?.steps, 1)
        XCTAssertEqual(store.timers.first?.label, "Tea")
        XCTAssertEqual(store.phones.first?.connected, true)
        XCTAssertEqual(store.phoneURL, "https://mac.ts.net/")

        store.handle(["t": "task", "task": ["id": "t2", "goal": "music", "state": "running", "steps": []]])
        store.handle(["t": "task", "task": ["id": "t1", "goal": "weather", "state": "failed", "steps": [], "error": "offline"]])
        XCTAssertEqual(store.tasks.map(\.id), ["t1", "t2"])
        XCTAssertEqual(store.tasks.first?.error, "offline")

        store.handle(["t": "models", "models": ["a", "b"], "active": "b"])
        XCTAssertEqual(store.models, ["a", "b"])
        XCTAssertEqual(store.model, "b")
        store.switchModel("b")
        XCTAssertNotEqual(t.sent.last?["cmd"].string, "model")   // already active: nothing sent
        store.switchModel("a")
        XCTAssertEqual(t.sent.last?["name"].string, "a")

        store.pairPhone()
        XCTAssertEqual(t.sent.last?["action"].string, "pair")
        store.handle(["t": "remote_pair", "link": "https://mac.ts.net/#pair=123", "code": "123", "seconds": 300, "qr": ""])
        XCTAssertEqual(store.pairing?.code, "123")
        store.setPhoneApprovals("d1", false)
        XCTAssertEqual(t.sent.last?["on"].bool, false)
        store.handle(["t": "remote", "running": false, "devices": []])
        XCTAssertFalse(store.phoneAppRunning)
        XCTAssertTrue(store.phones.isEmpty)

        store.handle(["t": "user", "text": "hi", "time": "10:00"])
        store.handle(["t": "cleared"])
        XCTAssertTrue(store.conversation.isEmpty)
        XCTAssertFalse(store.busy)
    }
}
