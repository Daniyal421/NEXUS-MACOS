import Foundation
import NexusKit
import SwiftUI

/// Everything you can ask NEXUS, from the catalog that ships with NEXUS itself
/// (nexus/ui/shell/commands.json, the same list the Linux sidebar shows).
struct SkillsView: View {
    @Environment(AppModel.self) private var app
    @Environment(NexusStore.self) private var store
    @State private var groups: [SkillGroup] = []
    @State private var query = ""
    @State private var loaded = false

    private var filtered: [SkillGroup] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return groups }
        return groups.compactMap { g in
            let items = g.items.filter { $0.say.lowercased().contains(q) || $0.does.lowercased().contains(q) || g.title.lowercased().contains(q) }
            return items.isEmpty ? nil : SkillGroup(title: g.title, items: items)
        }
    }

    var body: some View {
        Group {
            if groups.isEmpty && loaded {
                ContentUnavailableView("Skills Aren't Available Yet", systemImage: "sparkles",
                                       description: Text("The list of skills comes with NEXUS itself. Set up NEXUS and it appears here."))
            } else if filtered.isEmpty && !query.isEmpty {
                ContentUnavailableView.search(text: query)
            } else {
                List {
                    if query.isEmpty {
                        Section("Keyboard") {
                            LabeledContent("Open or close NEXUS", value: "⌥Space")
                            LabeledContent("Talk without the wake word", value: "⌃⌥Space")
                            LabeledContent("New conversation", value: "⌘N")
                        }
                    }
                    ForEach(filtered) { g in
                        Section(g.title) {
                            ForEach(g.items) { item in SkillRow(item: item, tryIt: tryIt) }
                        }
                    }
                }
                .listStyle(.inset)
            }
        }
        .searchable(text: $query, prompt: "Search skills")
        .task {
            if !loaded {
                groups = SkillCatalog.load()
                loaded = true
            }
        }
    }

    private func tryIt(_ say: String) {
        var text = say
        for prefix in ["\(store.wakeWord), ", "nexus, ", "\(store.name), "] where text.lowercased().hasPrefix(prefix.lowercased()) {
            text = String(text.dropFirst(prefix.count))
            break
        }
        text = text.prefix(1).uppercased() + text.dropFirst()
        app.draft = text
        app.section = .chat
    }
}

struct SkillRow: View {
    let item: Skill
    var tryIt: (String) -> Void
    @State private var hovering = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("“\(item.say)”").fontWeight(.medium)
                Text(item.does).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if !item.asks.isEmpty {
                    Label(item.asks, systemImage: "hand.raised").font(.caption).foregroundStyle(.orange)
                }
            }
            Spacer()
            if item.canTry {
                Button("Try") { tryIt(item.say) }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .opacity(hovering ? 1 : 0)
            }
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }
}

struct SkillGroup: Identifiable {
    var id: String { title }
    var title: String
    var items: [Skill]
}

struct Skill: Identifiable {
    var id: String { say + does }
    var say: String
    var does: String
    var asks: String
    /// Things you can type in chat (not "Nexus" on its own, or gestures).
    var canTry: Bool { say.count > 8 && !say.lowercased().hasPrefix("click") }
}

enum SkillCatalog {
    static func load() -> [SkillGroup] {
        for url in candidates {
            guard let data = try? Data(contentsOf: url),
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let groups = root["groups"] as? [[String: Any]] else { continue }
            return groups.compactMap { g in
                guard let title = g["section"] as? String, let items = g["items"] as? [[String: Any]] else { return nil }
                let skills = items.compactMap { i -> Skill? in
                    guard let say = i["say"] as? String, !isLinuxOnly(say) else { return nil }
                    return Skill(say: say, does: (i["does"] as? String) ?? "", asks: (i["asks"] as? String) ?? "")
                }
                return skills.isEmpty ? nil : SkillGroup(title: title, items: skills)
            }
        }
        return []
    }

    /// Entries about the Linux desktop's capsule and HUD, which don't exist on a Mac.
    private static func isLinuxOnly(_ say: String) -> Bool {
        let s = say.lowercased()
        return s.contains("capsule") || s.contains("hyprland") || s.contains("waybar")
    }

    private static var candidates: [URL] {
        let rel = "nexus/ui/shell/commands.json"
        return DaemonController.candidates.map { exe in
            // …/core/.venv/bin/nexus → …/core
            URL(fileURLWithPath: exe).resolvingSymlinksInPath()
                .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent(rel)
        }
    }
}
