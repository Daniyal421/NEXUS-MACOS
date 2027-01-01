import NexusKit
import SwiftUI

struct AgentsView: View {
    @Environment(NexusStore.self) private var store
    @State private var goal = ""
    @State private var openID: String?

    private var current: AgentRun? {
        if let openID, let r = store.agents.first(where: { $0.id == openID }) { return r }
        return store.activeAgent ?? store.agents.first
    }

    var body: some View {
        Form {
            Section {
                TextField("Goal", text: $goal,
                          prompt: Text("e.g. find three budget mechanical keyboards and save a comparison to my notes"),
                          axis: .vertical)
                    .lineLimit(2...5)
                    .labelsHidden()
                HStack {
                    Spacer()
                    Button("Start Agent") { start() }
                        .buttonStyle(.borderedProminent)
                        .disabled(goal.trimmingCharacters(in: .whitespacesAndNewlines).count < 5)
                }
            } header: {
                Text("New goal")
            } footer: {
                Text("An agent works through a multi-step goal in the background: it plans, uses apps, files, the browser and the terminal, and recovers when a step fails. Anything risky still asks you first.")
            }

            if let run = current {
                RunSection(run: run)
            }

            if !store.schedules.isEmpty {
                Section("Scheduled") {
                    ForEach(store.schedules) { s in
                        HStack {
                            Label(s.text, systemImage: "calendar.badge.clock")
                            Spacer()
                            Button("Remove", role: .destructive) { store.agent("unschedule", s.id) }
                                .buttonStyle(.borderless)
                        }
                    }
                }
            }

            let earlier = store.agents.filter { $0.id != current?.id }
            if !earlier.isEmpty {
                Section("Earlier runs") {
                    ForEach(earlier) { r in
                        Button { openID = r.id } label: {
                            HStack {
                                StatusDot(color: StatusColor.of(r.state))
                                Text(r.goal).lineLimit(1).foregroundStyle(.primary)
                                Spacer()
                                Text(r.state.humanized).foregroundStyle(.secondary)
                                Image(systemName: "chevron.right").foregroundStyle(.tertiary).font(.caption)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func start() {
        let g = goal.trimmingCharacters(in: .whitespacesAndNewlines)
        guard g.count >= 5 else { return }
        store.startAgent(g)
        goal = ""
        openID = nil
    }
}

struct RunSection: View {
    let run: AgentRun
    @Environment(NexusStore.self) private var store
    @State private var showLog = false

    var body: some View {
        Section {
            LabeledContent("Status") {
                HStack(spacing: 6) {
                    StatusDot(color: StatusColor.of(run.state))
                    Text(run.state.humanized)
                    if !run.model.isEmpty { Text("· \(run.model)").foregroundStyle(.secondary) }
                }
            }
            if !run.steps.isEmpty {
                let done = run.steps.filter { $0.state == "done" }.count
                ProgressView(value: Double(done), total: Double(run.steps.count)) {
                    Text("\(done) of \(run.steps.count) steps")
                        .font(.caption).foregroundStyle(.secondary)
                }
                ForEach(run.steps) { step in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        StepMark(state: step.state)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(step.text).foregroundStyle(step.state == "pending" ? .secondary : .primary)
                            if !step.result.isEmpty {
                                Text(step.result).font(.caption).foregroundStyle(.secondary).lineLimit(3)
                            }
                        }
                    }
                }
            }
            if !run.report.isEmpty {
                Text(markdown(run.report)).textSelection(.enabled)
            }
            if run.isActive {
                HStack {
                    Spacer()
                    Button(run.state == "paused" ? "Resume" : "Pause") {
                        store.agent(run.state == "paused" ? "resume" : "pause", run.id)
                    }
                    Button("Stop", role: .destructive) { store.agent("stop", run.id) }
                }
            }
            DisclosureGroup("Action log", isExpanded: $showLog) {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(run.log.reversed().prefix(60)) { e in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(e.time, format: .dateTime.hour().minute().second()).foregroundStyle(.tertiary)
                            Text(e.text)
                                .foregroundStyle(e.ok == false || e.kind == "error" ? Color.red : e.kind == "action" ? Color.primary : Color.secondary)
                        }
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } header: {
            Text(run.goal)
        }
    }
}

struct StepMark: View {
    var state: String
    var body: some View {
        Group {
            switch state {
            case "done": Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            case "failed": Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
            case "running": ProgressView().controlSize(.small)
            case "skipped": Image(systemName: "minus.circle").foregroundStyle(.tertiary)
            default: Image(systemName: "circle").foregroundStyle(.tertiary)
            }
        }
        .frame(width: 16)
    }
}
