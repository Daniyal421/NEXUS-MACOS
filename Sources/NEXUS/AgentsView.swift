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
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                goalBox
                if let run = current {
                    RunCard(run: run)
                } else {
                    Text("Agent mode works through multi-step goals in the background: it plans, uses apps, files, the browser and the terminal, and recovers when a step fails. Risky actions still ask you first.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                if !store.schedules.isEmpty {
                    SectionLabel(text: "Scheduled")
                    ForEach(store.schedules) { s in
                        Card(padding: 10) {
                            HStack {
                                Image(systemName: "calendar.badge.clock").foregroundStyle(Theme.violet)
                                Text(s.text).font(.system(size: 12, design: .rounded))
                                Spacer()
                                Button { store.agent("unschedule", s.id) } label: { Image(systemName: "xmark.circle.fill") }
                                    .buttonStyle(.plain).foregroundStyle(.tertiary).help("Remove")
                            }
                        }
                    }
                }
                let earlier = store.agents.filter { $0.id != current?.id }
                if !earlier.isEmpty {
                    SectionLabel(text: "Earlier runs")
                    ForEach(earlier) { r in
                        Button { openID = r.id } label: {
                            Card(padding: 10) {
                                HStack {
                                    Circle().fill(Theme.stateColor(r.state)).frame(width: 7, height: 7)
                                    Text(r.goal).font(.system(size: 12, design: .rounded)).lineLimit(1)
                                    Spacer()
                                    Text(r.state).font(.system(size: 10)).foregroundStyle(.tertiary)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(16)
            .padding(.bottom, store.approval == nil ? 0 : 220)
        }
        .scrollIndicators(.never)
    }

    private var goalBox: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField("Give the agent a goal… e.g. “find three budget mechanical keyboards and save a comparison to my notes”",
                      text: $goal, axis: .vertical)
                .textFieldStyle(.plain).font(.system(size: 12, design: .rounded)).lineLimit(2...5)
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.card))
            PillButton(title: "Start", symbol: "play.fill", prominent: true) {
                let g = goal.trimmingCharacters(in: .whitespacesAndNewlines)
                guard g.count >= 5 else { return }
                store.startAgent(g)
                goal = ""
                openID = nil
            }
        }
    }
}

struct RunCard: View {
    let run: AgentRun
    @Environment(NexusStore.self) private var store
    @State private var showLog = true

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 10) {
                    Orb(state: run.isActive && run.state != "paused" ? "working" : "idle", size: 22)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(run.goal).font(.system(size: 13, weight: .semibold, design: .rounded))
                        Text(run.state.uppercased() + (run.model.isEmpty ? "" : "  ·  \(run.model)"))
                            .font(.system(size: 9, weight: .bold, design: .rounded)).tracking(1.1)
                            .foregroundStyle(Theme.stateColor(run.state))
                    }
                }
                if !run.steps.isEmpty {
                    let done = run.steps.filter { $0.state == "done" }.count
                    ProgressView(value: Double(done), total: Double(run.steps.count)).tint(Theme.pink)
                }
                ForEach(run.steps) { step in
                    HStack(alignment: .top, spacing: 8) {
                        StepMark(state: step.state)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(step.id + 1). \(step.text)").font(.system(size: 12, design: .rounded))
                                .foregroundStyle(step.state == "running" ? .primary : .secondary)
                            if !step.result.isEmpty {
                                Text(step.result).font(.system(size: 10, design: .rounded)).foregroundStyle(.tertiary).lineLimit(3)
                            }
                        }
                    }
                }
                if !run.report.isEmpty {
                    Text(run.report).font(.system(size: 12, design: .rounded)).textSelection(.enabled)
                        .padding(10).background(RoundedRectangle(cornerRadius: 10).fill(Theme.pink.opacity(0.08)))
                }
                if run.isActive {
                    HStack {
                        PillButton(title: run.state == "paused" ? "Resume" : "Pause", symbol: run.state == "paused" ? "play.fill" : "pause.fill") {
                            store.agent(run.state == "paused" ? "resume" : "pause", run.id)
                        }
                        PillButton(title: "Stop", symbol: "stop.fill", destructive: true) { store.agent("stop", run.id) }
                    }
                }
                Button { withAnimation(.snappy) { showLog.toggle() } } label: {
                    HStack {
                        SectionLabel(text: "Action log")
                        Image(systemName: showLog ? "chevron.down" : "chevron.right").font(.system(size: 9)).foregroundStyle(.tertiary)
                    }
                }
                .buttonStyle(.plain)
                if showLog {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(run.log.reversed().prefix(40)) { e in
                            HStack(alignment: .top, spacing: 6) {
                                Text(e.time, format: .dateTime.hour().minute().second())
                                    .foregroundStyle(.quaternary)
                                Text(e.text)
                                    .foregroundStyle(e.kind == "action" ? .primary : (e.ok == false || e.kind == "error") ? Theme.red : .secondary)
                            }
                            .font(.system(size: 10, design: .monospaced))
                        }
                    }
                }
            }
        }
    }
}

struct StepMark: View {
    var state: String
    var body: some View {
        Group {
            switch state {
            case "done": Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.green)
            case "failed": Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.red)
            case "running": ProgressView().controlSize(.mini)
            case "skipped": Image(systemName: "minus.circle").foregroundStyle(.tertiary)
            default: Image(systemName: "circle").foregroundStyle(.tertiary)
            }
        }
        .font(.system(size: 12))
        .frame(width: 14)
    }
}
