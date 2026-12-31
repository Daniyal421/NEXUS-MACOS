import NexusKit
import SwiftUI

struct ChatView: View {
    @Environment(NexusStore.self) private var store
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        if store.conversation.isEmpty && !store.busy {
                            EmptyChat { draft = $0; send() }
                        }
                        ForEach(store.conversation) { msg in
                            Bubble(message: msg).id(msg.id)
                        }
                        if store.busy {
                            LiveTurn().id("live")
                        }
                        Color.clear.frame(height: store.approval == nil ? 8 : 220).id("bottom")
                    }
                    .padding(.horizontal, 16).padding(.top, 4)
                }
                .scrollIndicators(.never)
                .onChange(of: store.conversation.count) { _, _ in withAnimation { proxy.scrollTo("bottom", anchor: .bottom) } }
                .onChange(of: store.streaming) { _, _ in proxy.scrollTo("bottom", anchor: .bottom) }
                .onAppear { proxy.scrollTo("bottom", anchor: .bottom) }
            }
            composer
        }
        .onAppear { focused = true }
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField("Ask \(store.name) anything…", text: $draft, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 13, design: .rounded))
                .lineLimit(1...6)
                .focused($focused)
                .onSubmit(send)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.card))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(focused ? Theme.pink.opacity(0.5) : Theme.hairline))
            if store.busy {
                RoundIcon(symbol: "stop.fill", fill: AnyShapeStyle(Theme.red)) { store.cancel() }.help("Stop")
            } else if store.state == "listening" {
                RoundIcon(symbol: "mic.fill", fill: AnyShapeStyle(Theme.red)) { store.cancel() }.help("Listening: click to stop")
            } else if draft.trimmingCharacters(in: .whitespaces).isEmpty {
                RoundIcon(symbol: "mic.fill", fill: AnyShapeStyle(Theme.accent)) { store.talk() }.help("Talk (⌃⌥Space)")
            } else {
                RoundIcon(symbol: "arrow.up", fill: AnyShapeStyle(Theme.accent)) { send() }.help("Send (Return)")
            }
        }
        .padding(14)
    }

    private func send() {
        store.submit(draft)
        draft = ""
    }
}

struct RoundIcon: View {
    var symbol: String
    var fill: AnyShapeStyle
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                .frame(width: 38, height: 38).background(Circle().fill(fill))
                .shadow(color: Theme.pink.opacity(0.35), radius: 8)
        }
        .buttonStyle(.plain)
    }
}

struct Bubble: View {
    @Environment(NexusStore.self) private var store
    let message: ChatMessage
    @State private var showSteps = false

    var body: some View {
        let mine = message.role == .user
        VStack(alignment: mine ? .trailing : .leading, spacing: 4) {
            if message.role == .proactive {
                Label(store.name, systemImage: "sparkles").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.pink)
            }
            Text(markdown(message.text))
                .font(.system(size: 13, design: .rounded))
                .textSelection(.enabled)
                .padding(.horizontal, 13).padding(.vertical, 9)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(mine ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Theme.card))
                )
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(message.ok ? Color.clear : Theme.red.opacity(0.5)))
                .foregroundStyle(mine ? .white : .primary)
            if !message.steps.isEmpty {
                Button {
                    withAnimation(.snappy) { showSteps.toggle() }
                } label: {
                    Label("\(message.steps.count) step\(message.steps.count == 1 ? "" : "s")", systemImage: showSteps ? "chevron.down" : "chevron.right")
                        .font(.system(size: 10, weight: .semibold)).foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                if showSteps {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(message.steps, id: \.self) { s in
                            Text(s).font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            if !message.time.isEmpty {
                Text(message.time).font(.system(size: 9)).foregroundStyle(.quaternary)
            }
        }
        .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
        .padding(mine ? .leading : .trailing, 40)
    }

    private func markdown(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
    }
}

/// The turn in progress: the steps NEXUS is taking and the reply as it streams in.
struct LiveTurn: View {
    @Environment(NexusStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(store.steps) { s in
                HStack(spacing: 6) {
                    if s.phase == "started" {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: s.phase == "completed" ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .foregroundStyle(s.phase == "completed" ? Theme.green : Theme.red).font(.system(size: 11))
                    }
                    Text(s.summary).font(.system(size: 11, design: .rounded)).foregroundStyle(.secondary).lineLimit(2)
                }
                .transition(.opacity.combined(with: .move(edge: .leading)))
            }
            if !store.streaming.isEmpty {
                Text(store.streaming)
                    .font(.system(size: 13, design: .rounded))
                    .padding(.horizontal, 13).padding(.vertical, 9)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.card))
            } else if store.steps.isEmpty {
                TypingDots()
            }
        }
        .animation(.snappy, value: store.steps)
    }
}

struct TypingDots: View {
    @State private var phase = 0.0
    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<3) { i in
                Circle().fill(Theme.accent).frame(width: 7, height: 7)
                    .opacity(0.3 + 0.7 * max(0, sin(phase - Double(i) * 0.7)))
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.card))
        .onAppear { withAnimation(.linear(duration: 1.2).repeatForever(autoreverses: false)) { phase = .pi * 2 } }
    }
}

struct EmptyChat: View {
    var pick: (String) -> Void
    private let ideas = [
        ("sun.max.fill", "What's the weather like today?"),
        ("bolt.horizontal.fill", "Work on this in the background: tidy my Downloads folder"),
        ("books.vertical.fill", "What did I save about my trip?"),
        ("display", "What's on my screen?"),
    ]

    var body: some View {
        VStack(spacing: 14) {
            Orb(state: "idle", size: 72).padding(.top, 40)
            Text("Good to see you").font(.system(size: 20, weight: .bold, design: .rounded))
            Text("Type, or press ⌃⌥Space and talk.").font(.callout).foregroundStyle(.secondary)
            VStack(spacing: 8) {
                ForEach(ideas, id: \.1) { icon, text in
                    Button { pick(text) } label: {
                        HStack(spacing: 10) {
                            Image(systemName: icon).foregroundStyle(Theme.pink).frame(width: 18)
                            Text(text).font(.system(size: 12, design: .rounded)).multilineTextAlignment(.leading)
                            Spacer()
                        }
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, 8)
        }
        .frame(maxWidth: .infinity)
    }
}
