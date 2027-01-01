import NexusKit
import SwiftUI
import UniformTypeIdentifiers

struct MemoryView: View {
    @Environment(NexusStore.self) private var store
    @State private var kind = 0   // 0 files & notes · 1 remembered facts
    @State private var query = ""
    @State private var dropping = false
    @State private var picking = false
    @State private var writingNote = false

    private var shown: [MemoryItem] {
        if !query.isEmpty, let s = store.librarySearch, s.query == query { return s.items }
        return store.library
    }

    static let types: [UTType] = [.pdf, .plainText, .commaSeparatedText, .png, .jpeg, .webP, .bmp,
                                  UTType(filenameExtension: "md") ?? .plainText,
                                  UTType(filenameExtension: "docx") ?? .data,
                                  UTType(filenameExtension: "xlsx") ?? .data]

    var body: some View {
        Group {
            if kind == 0 { files } else { facts }
        }
        .searchable(text: $query, prompt: kind == 0 ? "Search names, tags and contents" : "Search what \(store.name) remembers")
        .onChange(of: query) { _, _ in search() }
        .onChange(of: kind) { _, k in query = ""; if k == 1 { store.loadFacts() } }
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("Show", selection: $kind) {
                    Text("Files & Notes").tag(0)
                    Text("Remembered").tag(1)
                }
                .pickerStyle(.segmented)
                .fixedSize()
            }
            ToolbarItemGroup(placement: .primaryAction) {
                Button { writingNote = true } label: { Label("New Note", systemImage: "note.text.badge.plus") }
                    .help("Type or paste a note")
                Button { picking = true } label: { Label("Add Files", systemImage: "plus") }
                    .help("Add files to memory")
            }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: Self.types, allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { store.addFiles(urls) }
        }
        .sheet(isPresented: $writingNote) { NoteSheet() }
        .onDrop(of: [.fileURL], isTargeted: $dropping) { providers in
            for p in providers {
                _ = p.loadObject(ofClass: URL.self) { url, _ in
                    if let url { Task { @MainActor in store.addFiles([url]) } }
                }
            }
            kind = 0
            return true
        }
        .overlay {
            if dropping {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [8, 5]))
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.accentColor.opacity(0.06)))
                    .overlay(Label("Drop to add to memory", systemImage: "tray.and.arrow.down").font(.title3.weight(.medium)))
                    .padding(12)
                    .allowsHitTesting(false)
            }
        }
        .onAppear { if kind == 1 { store.loadFacts() } }
    }

    private func search() {
        if kind == 0 { if !query.isEmpty { store.searchLibrary(query) } } else { store.loadFacts(query: query) }
    }

    @ViewBuilder private var files: some View {
        if shown.isEmpty {
            if query.isEmpty {
                ContentUnavailableView {
                    Label("Nothing Saved Yet", systemImage: "books.vertical")
                } description: {
                    Text("Add notes, manuals, timetables or screenshots, then ask about them in chat. \(store.name) uses only the parts that match and says which items it used. Everything stays on this Mac.")
                } actions: {
                    Button("Add Files…") { picking = true }.buttonStyle(.borderedProminent)
                    Button("New Note…") { writingNote = true }
                }
            } else {
                ContentUnavailableView.search(text: query)
            }
        } else {
            List {
                ForEach(shown) { item in LibraryRow(item: item) }
            }
            .listStyle(.inset(alternatesRowBackgrounds: true))
        }
    }

    @ViewBuilder private var facts: some View {
        if store.facts.isEmpty {
            if query.isEmpty {
                ContentUnavailableView("Nothing Remembered Yet", systemImage: "brain",
                                       description: Text("When you tell \(store.name) something about yourself, it shows up here. You can pin it or make it forget."))
            } else {
                ContentUnavailableView.search(text: query)
            }
        } else {
            List {
                ForEach(store.facts) { f in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: f.pinned ? "pin.fill" : "circle.fill")
                            .font(.system(size: f.pinned ? 11 : 5))
                            .foregroundStyle(f.pinned ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                            .frame(width: 14)
                        Text(f.content).textSelection(.enabled)
                        Spacer()
                        if !f.kind.isEmpty { Text(f.kind.humanized).font(.caption).foregroundStyle(.secondary) }
                    }
                    .padding(.vertical, 2)
                    .contextMenu {
                        Button(f.pinned ? "Unpin" : "Pin") { store.fact("pin", f, query: query) }
                        Divider()
                        Button("Forget", role: .destructive) { store.fact("delete", f, query: query) }
                    }
                    .swipeActions {
                        Button("Forget", role: .destructive) { store.fact("delete", f, query: query) }
                        Button(f.pinned ? "Unpin" : "Pin") { store.fact("pin", f, query: query) }.tint(.orange)
                    }
                }
            }
            .listStyle(.inset(alternatesRowBackgrounds: true))
        }
    }
}

struct NoteSheet: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("New Note").font(.headline)
            TextEditor(text: $text)
                .font(.body)
                .frame(minHeight: 180)
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(nsColor: .separatorColor)))
            Text("The first line becomes the title. Don't put passwords here.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    store.addNote(text)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 480)
    }
}

struct LibraryRow: View {
    let item: MemoryItem
    @Environment(NexusStore.self) private var store
    @State private var editing = false
    @State private var viewing = false
    @State private var confirmDelete = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(item.status == "error" ? AnyShapeStyle(.red) : AnyShapeStyle(.tint))
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title).fontWeight(.medium).lineLimit(1)
                Text(subtitle).font(.caption).foregroundStyle(item.status == "error" ? .red : .secondary).lineLimit(2)
                if !item.tags.isEmpty {
                    Text(item.tags.map { "#" + $0 }.joined(separator: "  ")).font(.caption).foregroundStyle(.tint)
                }
            }
            Spacer()
            if item.status == "indexing" { ProgressView().controlSize(.small) }
            Toggle("Use in answers", isOn: Binding(get: { item.enabled }, set: { store.library("toggle", id: item.id, ["enabled": .bool($0)]) }))
                .toggleStyle(.switch).controlSize(.small).labelsHidden()
                .help("Use in answers")
        }
        .padding(.vertical, 4)
        .opacity(item.enabled ? 1 : 0.55)
        .contextMenu {
            Button("View Contents") { store.library("view", id: item.id); viewing = true }
            Button("Rename and Tag…") { editing = true }
            Divider()
            Button("Delete…", role: .destructive) { confirmDelete = true }
        }
        .sheet(isPresented: $editing) { RenameSheet(item: item) }
        .sheet(isPresented: $viewing) { ContentsSheet(item: item) }
        .confirmationDialog("Delete “\(item.title)” from memory?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) { store.library("delete", id: item.id) }
        } message: {
            Text("Its index is removed too. The original file isn't touched.")
        }
    }

    private var icon: String {
        switch item.kind {
        case "pdf": return "doc.richtext"
        case "image": return "photo"
        case "note": return "note.text"
        case "xlsx", "csv": return "tablecells"
        default: return "doc.text"
        }
    }

    private var subtitle: String {
        if item.status == "indexing" { return "Indexing…" }
        if item.status == "error" { return item.error }
        let size = ByteCountFormatter.string(fromByteCount: Int64(item.size), countStyle: .file)
        return "\(item.kind.uppercased()) · \(size) · \(item.chunks) passages" + (item.enabled ? "" : " · not used")
    }
}

struct RenameSheet: View {
    let item: MemoryItem
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var tags = ""

    var body: some View {
        Form {
            TextField("Name", text: $title)
            TextField("Tags", text: $tags, prompt: Text("comma-separated"))
        }
        .formStyle(.grouped)
        .frame(width: 420)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    if title != item.title { store.library("rename", id: item.id, ["title": .string(title)]) }
                    store.library("tags", id: item.id, ["tags": .array(tags.split(separator: ",").map { .string($0.trimmingCharacters(in: .whitespaces)) })])
                    dismiss()
                }
            }
        }
        .onAppear { title = item.title; tags = item.tags.joined(separator: ", ") }
    }
}

struct ContentsSheet: View {
    let item: MemoryItem
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(item.title).font(.headline)
            ScrollView {
                Text(store.libraryText?.id == item.id ? (store.libraryText?.text ?? "") : "Loading…")
                    .font(.system(.callout, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
            }
            .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .textBackgroundColor)))
            HStack {
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 620, height: 480)
    }
}
