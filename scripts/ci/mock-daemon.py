#!/usr/bin/env python3
"""A stand-in NEXUS daemon for CI screenshots: answers on NEXUS's socket with sample data.

    python3 scripts/ci/mock-daemon.py        # runs until killed
"""
import json
import os
import socket
import threading
import time

PATH = f"/tmp/nexus-{os.getuid()}/shell.sock"
NOW = time.time()

HELLO = {
    "t": "hello", "version": "0.4.0", "state": "idle", "mode": "normal", "cuteEnabled": True,
    "model": "qwen3:4b-instruct", "name": "NEXUS", "voiceRunning": True, "voice": "sleep", "wakeWord": "nexus",
    "micMuted": False, "configFile": "~/.config/nexus/config.toml",
    "conversation": [
        {"role": "user", "text": "What's the weather like this afternoon?", "time": "14:02"},
        {"role": "assistant", "text": "Mostly sunny and **19°C**, with a light breeze from the west. "
                                      "Rain is unlikely before 8 pm, so you won't need an umbrella.", "time": "14:02"},
        {"role": "user", "text": "Remind me to call the bank at 4", "time": "14:03"},
        {"role": "assistant", "text": "Done: I'll remind you at 16:00 to call the bank.", "time": "14:03"},
    ],
    "approval": None,
    "tasks": [
        {"id": "t3", "goal": "Remind me to call the bank at 4", "state": "completed", "steps": [{}]},
        {"id": "t2", "goal": "What's the weather like this afternoon?", "state": "completed", "steps": [{}]},
        {"id": "t1", "goal": "Open my notes from yesterday", "state": "failed", "steps": [{}, {}], "error": "No notes found for 31 December"},
    ],
    "timers": [{"id": "x", "label": "Call the bank", "kind": "timer", "ends_at": (NOW + 6500) * 1000, "seconds": 6500}],
    "health": [
        {"name": "ollama", "status": "ok", "detail": "4 models"},
        {"name": "voice", "status": "ok", "detail": "Phonon 2.5 · Kokoro"},
        {"name": "memory", "status": "ok", "detail": "128 memories"},
        {"name": "browser", "status": "degraded", "detail": "Zen not installed"},
    ],
    "library": [
        {"id": 1, "title": "Flat lease 2026", "kind": "pdf", "size": 482000, "tags": ["home"], "enabled": True, "status": "ready", "chunks": 41},
        {"id": 2, "title": "Train timetable", "kind": "image", "size": 210000, "tags": [], "enabled": True, "status": "ready", "chunks": 3},
        {"id": 3, "title": "Packing list", "kind": "note", "size": 900, "tags": ["trip"], "enabled": False, "status": "ready", "chunks": 1},
    ],
    "agents": [{
        "id": "a1", "goal": "Find three budget mechanical keyboards and save a comparison to my notes",
        "state": "running", "created": NOW, "model": "qwen3:4b-instruct", "report": "",
        "steps": [
            {"text": "Search for budget mechanical keyboards", "state": "done", "result": "12 candidates"},
            {"text": "Compare switches, layout and price", "state": "running", "result": ""},
            {"text": "Save the comparison to Notes", "state": "pending", "result": ""},
        ],
        "log": [{"t": NOW - 30, "kind": "action", "text": "web_search budget mechanical keyboard"},
                {"t": NOW - 12, "kind": "result", "text": "12 results", "ok": True}],
    }],
    "agentSchedules": [{"id": "s1", "text": "Every Monday at 9: summarise my week's calendar"}],
    "away": {"on": False, "steps": []},
    "remote": {"enabled": True, "running": True, "url": "https://mac.example.ts.net/", "connected": ["p1"],
               "devices": [{"id": "p1", "name": "iPhone", "paired": (NOW - 86400 * 3) * 1000, "lastSeen": NOW * 1000, "canApprove": True}]},
}


def serve(conn: socket.socket) -> None:
    def send(m: dict) -> None:
        conn.sendall((json.dumps(m) + "\n").encode())
    buf = b""
    try:
        while True:
            data = conn.recv(65536)
            if not data:
                return
            buf += data
            while b"\n" in buf:
                line, buf = buf.split(b"\n", 1)
                try:
                    cmd = json.loads(line).get("cmd")
                except ValueError:
                    continue
                if cmd == "hello":
                    send(HELLO)
                elif cmd == "models":
                    send({"t": "models", "models": ["gemma3:4b", "qwen2.5-coder:3b", "qwen3:4b-instruct"], "active": "qwen3:4b-instruct"})
                elif cmd == "memories":
                    send({"t": "memories", "items": [
                        {"id": 1, "kind": "preference", "content": "Prefers tea to coffee", "pinned": True},
                        {"id": 2, "kind": "fact", "content": "Works from home on Fridays", "pinned": False}]})
    except OSError:
        return


def main() -> None:
    os.makedirs(os.path.dirname(PATH), mode=0o700, exist_ok=True)
    if os.path.exists(PATH):
        os.unlink(PATH)
    srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    srv.bind(PATH)
    srv.listen(4)
    while True:
        conn, _ = srv.accept()
        threading.Thread(target=serve, args=(conn,), daemon=True).start()


if __name__ == "__main__":
    main()
