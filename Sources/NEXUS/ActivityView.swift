import NexusKit
import SwiftUI

struct ActivityView: View {
    @Environment(NexusStore.self) private var store

    var body: some View {
        Form {
            Section("Right now") {
                LabeledContent("State") {
                    HStack(spacing: 6) {
                        StatusDot(color: StatusColor.of(store.state == "idle" ? "online" : store.state))
                        Text(stateTitle(store.state, connected: store.connected))
                    }
                }
                if !store.detail.isEmpty {
                    LabeledContent("Doing", value: store.detail)
                }
                ForEach(store.steps) { s in
                    HStack(spacing: 8) {
                        if s.phase == "started" {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: s.phase == "completed" ? "checkmark.circle.fill" : "xmark.circle.fill")
                                .foregroundStyle(s.phase == "completed" ? .green : .red)
                        }
                        Text(s.summary)
                        Spacer()
                        Text(s.tool).font(.caption.monospaced()).foregroundStyle(.tertiary)
                    }
                }
                if !store.heard.isEmpty {
                    LabeledContent("Last heard", value: "“\(store.heard)”")
                }
                LabeledContent("Microphone", value: store.voiceRunning ? "Listening for “\(store.wakeWord.capitalized)”" : "Off")
            }

            if !store.timers.isEmpty {
                Section("Timers") {
                    ForEach(store.timers) { t in
                        LabeledContent {
                            if t.endsAt > .now {
                                Text(timerInterval: Date.now...t.endsAt, countsDown: true).monospacedDigit()
                            } else {
                                Text("Done")
                            }
                        } label: {
                            Label(t.label, systemImage: t.kind == "focus" ? "brain.head.profile" : "timer")
                        }
                    }
                }
            }

            Section("Recent requests") {
                if store.tasks.isEmpty {
                    Text("Nothing yet.").foregroundStyle(.secondary)
                }
                ForEach(store.tasks) { t in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        StatusDot(color: StatusColor.of(t.state))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(t.goal).lineLimit(2)
                            if !t.error.isEmpty {
                                Text(t.error).font(.caption).foregroundStyle(.red).lineLimit(2)
                            }
                        }
                        Spacer()
                        Text(t.steps == 0 ? t.state.humanized : "\(t.steps) step\(t.steps == 1 ? "" : "s")")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }

            Section("Components") {
                if store.health.isEmpty {
                    Text("No reports yet.").foregroundStyle(.secondary)
                }
                ForEach(store.health) { h in
                    LabeledContent {
                        Text(h.detail.isEmpty ? h.status.humanized : h.detail).lineLimit(2)
                    } label: {
                        HStack(spacing: 8) {
                            StatusDot(color: StatusColor.of(h.status))
                            Text(h.name.humanized)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}
