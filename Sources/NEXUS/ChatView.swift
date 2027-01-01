import AppKit
import NexusKit
import SwiftUI

struct ChatView: View {
    @Environment(NexusStore.self) private var store
    @Environment(AppModel.self) private var app
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 20) {
                        if store.conversation.isEmpty && !store.busy {
                            ChatWelcome { draft = $0; send() }
                        }
                        ForEach(store.conversation) { msg in
                            MessageRow(message: msg).id(msg.id)
                        }
                        if store.busy {
                            LiveTurn().id("live")
                        }
                        Color.clear.frame(height: 1).id("bottom")
                    }
                    .padding(.horizontal, 28).padding(.vertical, 24)
                    .frame(maxWidth: 780)
                    .frame(maxWidth: .infinity)
                }
                .onChange(of: store.conversation.count) { _, _ in withAnimation { proxy.scrollTo("bottom", anchor: .bottom) } }
                .onChange(of: store.streaming) { _, _ in proxy.scrollTo("bottom", anchor: .bottom) }
                .onChange(of: store.steps.count) { _, _ in proxy.scrollTo("bottom", anchor: .bottom) }
                .onAppear { proxy.scrollTo("bottom", anchor: .bottom) }
            }
            Divider()
            composer
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if store.cuteEnabled {
                    Picker("Mode", selection: Binding(get: { store.mode }, set: { if $0 != store.mode { store.toggleMode() } })) {
                        Text("Normal").tag("normal")
                        Text("Cute").tag("cute")
                    }
                    .pickerStyle(.segmented)
                    .help("Personality")
                }
                Toggle(isOn: Binding(get: { store.voiceRunning }, set: { store.setVoice($0) })) {
                    Label("Microphone", systemImage: store.voiceRunning ? "mic.fill" : "mic.slash")
                }
                .help(store.voiceRunning ? "Listening for “\(store.wakeWord.capitalized)”: click to turn the microphone off"
                                         : "Microphone off: click to listen for “\(store.wakeWord.capitalized)”")
                Button { store.newConversation() } label: {
                    Label("New Conversation", systemImage: "square.and.pencil")
                }
                .help("New conversation (⌘N)")
            }
        }
        .onAppear {
            focused = true
            if let d = app.draft { draft = d; app.draft = nil }
        }
        .onChange(of: app.draft) { _, d in
            if let d { draft = d; app.draft = nil; focused = true }
        }
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField("Message \(store.name)", text: $draft, axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(1...8)
                .focused($focused)
                .onSubmit(send)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(nsColor: .textBackgroundColor)))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(focused ? Color.accentColor.opacity(0.6) : Color(nsColor: .separatorColor)))
            actionButton
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .frame(maxWidth: 812)
        .frame(maxWidth: .infinity)
        .background(.bar)
    }

    @ViewBuilder private var actionButton: some View {
        if store.busy {
            circleButton("stop.fill", tint: .red, help: "Stop") { store.cancel() }
        } else if store.state == "listening" {
            circleButton("waveform", tint: .red, help: "Listening: click to stop") { store.cancel() }
        } else if draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            circleButton("mic.fill", tint: .accentColor, help: "Talk (⌃⌥Space)") { store.talk() }
        } else {
            circleButton("arrow.up", tint: .accentColor, help: "Send (Return)") { send() }
        }
    }

    private func circleButton(_ symbol: String, tint: Color, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).frame(width: 18, height: 18)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.circle)
        .controlSize(.large)
        .tint(tint)
        .help(help)
    }

    private func send() {
        store.submit(draft)
        draft = ""
    }
}

struct MessageRow: View {
    @Environment(NexusStore.self) private var store
    let message: ChatMessage

    var body: some View {
        if message.role == .user {
            HStack {
                Spacer(minLength: 80)
                Text(markdown(message.text))
                    .textSelection(.enabled)
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.accentColor))
                    .foregroundStyle(.white)
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    if message.role == .proactive {
                        Image(systemName: "sparkles").foregroundStyle(.tint)
                    }
                    Text(store.name).font(.callout.weight(.semibold))
                    if !message.time.isEmpty {
                        Text(message.time).font(.caption).foregroundStyle(.tertiary)
                    }
                }
                Text(markdown(message.text))
                    .textSelection(.enabled)
                    .lineSpacing(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if !message.ok {
                    Label("Something went wrong", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption).foregroundStyle(.red)
                }
                if !message.steps.isEmpty {
                    DisclosureGroup {
                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(message.steps, id: \.self) { s in
                                Text(s).font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    } label: {
                        Text("\(message.steps.count) step\(message.steps.count == 1 ? "" : "s")")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.trailing, 40)
        }
    }
}

func markdown(_ s: String) -> AttributedString {
    (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
}

/// The turn in progress: the steps NEXUS is taking and the reply as it streams in.
struct LiveTurn: View {
    @Environment(NexusStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(store.name).font(.callout.weight(.semibold))
            ForEach(store.steps) { s in
                HStack(spacing: 8) {
                    if s.phase == "started" {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: s.phase == "completed" ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .foregroundStyle(s.phase == "completed" ? .green : .red)
                    }
                    Text(s.summary).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            if !store.streaming.isEmpty {
                Text(markdown(store.streaming)).lineSpacing(2)
            } else if store.steps.isEmpty {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Thinking…").foregroundStyle(.secondary)
                }
            }
        }
        .padding(.trailing, 40)
    }
}

struct ChatWelcome: View {
    @Environment(NexusStore.self) private var store
    var pick: (String) -> Void
    private let ideas = [
        ("sun.max", "What's the weather like today?"),
        ("tray.full", "Work on this in the background: tidy my Downloads folder"),
        ("books.vertical", "What did I save about my trip?"),
        ("macwindow", "What's on my screen?"),
    ]

    var body: some View {
        VStack(spacing: 10) {
            AppIconImage(size: 64).padding(.top, 48)
            Text("How can I help?").font(.title2.weight(.semibold))
            Text("Type below, press ⌃⌥Space and talk, or just say “\(store.wakeWord.capitalized)”.")
                .foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(ideas, id: \.1) { icon, text in
                    Button { pick(text) } label: {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: icon).foregroundStyle(.tint).frame(width: 18)
                            Text(text).multilineTextAlignment(.leading).foregroundStyle(.primary)
                            Spacer(minLength: 0)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, minHeight: 58, alignment: .topLeading)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.quaternary.opacity(0.6)))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: 560)
            .padding(.top, 18)
        }
        .frame(maxWidth: .infinity)
    }
}
