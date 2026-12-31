import NexusKit
import SwiftUI
import UniformTypeIdentifiers

struct MemoryView: View {
    @Environment(NexusStore.self) private var store
    @State private var section = 0
    @State private var query = ""
    @State private var dropping = false
    @State private var picking = false
    @State private var noteOpen = false
    @State private var note = ""

    private var shown: [LibraryItem] {
        if !query.isEmpty, let s = store.librarySearch, s.query == query { return s.items }
        return store.library
    }

    static let types: [UTType] = [.pdf, .plainText, .commaSeparatedText, .png, .jpeg, .webP, .bmp,
                                  UTType(filenameExtension: "md") ?? .plainText,
                                  UTType(filenameExtension: "docx") ?? .data,
                                  UTType(filenameExtension: "xlsx") ?? .data]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Picker("", selection: $section) {
                    Text("Files & notes  \(store.library.count)").tag(0)
                    Text("Remembered facts").tag(1)
                }
                .pickerStyle(.segmented).labelsHidden()
                .onChange(of: section) { _, s in query = ""; if s == 1 { store.loadFacts() } }

                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.tertiary)
                    TextField(section == 0 ? "Search names, tags and contents" : "Search what NEXUS remembers", text: $query)
                        .textFieldStyle(.plain)
                        .onSubmit(search)
                        .onChange(of: query) { _, _ in search() }
                }
                .padding(10)
                .background(Capsule().fill(Theme.card))

                if section == 0 { files } else { facts }
            }
            .padding(16)
            .padding(.bottom, store.approval == nil ? 0 : 220)
        }
        .scrollIndicators(.never)
        .fileImporter(isPresented: $picking, allowedContentTypes: Self.types, allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { store.addFiles(urls) }
        }
    }

    private func search() {
        if section == 0 { if !query.isEmpty { store.searchLibrary(query) } } else { store.loadFacts(query: query) }
    }

    @ViewBuilder private var files: some View {
        dropZone
        HStack {
            PillButton(title: noteOpen ? "Cancel" : "Type or paste a note", symbol: noteOpen ? "xmark" : "plus") { noteOpen.toggle() }
            Spacer()
        }
        if noteOpen {
            TextEditor(text: $note)
                .font(.system(size: 12, design: .rounded))
                .scrollContentBackground(.hidden)
                .frame(minHeight: 90)
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
            HStack {
                Text("The first line becomes the title. Don't put passwords here.").font(.caption).foregroundStyle(.tertiary)
                Spacer()
                PillButton(title: "Save note", symbol: "checkmark", prominent: true) {
                    guard !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                    store.addNote(note); note = ""; noteOpen = false
                }
            }
        }
        if shown.isEmpty {
            Text(query.isEmpty ? "Nothing here yet. Add your notes, manuals, timetables or screenshots and ask about them in chat: NEXUS uses only the parts that match, and says which items it used."
                               : "Nothing matches.")
                .font(.callout).foregroundStyle(.secondary)
        }
        ForEach(shown) { item in LibraryRow(item: item) }
    }

    private var dropZone: some View {
        VStack(spacing: 6) {
            Image(systemName: dropping ? "tray.and.arrow.down.fill" : "square.and.arrow.down.on.square")
                .font(.system(size: 22)).foregroundStyle(Theme.accent)
                .symbolEffect(.bounce, value: dropping)
            Text(dropping ? "Drop to add" : "Drop files here, or click to choose").font(.system(size: 12, weight: .semibold, design: .rounded))
            Text("PDF · DOCX · TXT · MD · CSV · XLSX · images\nkept and indexed on this Mac")
                .font(.system(size: 10)).foregroundStyle(.tertiary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 20)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(dropping ? Theme.pink.opacity(0.12) : Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
            .strokeBorder(dropping ? Theme.pink : Theme.hairline, style: StrokeStyle(lineWidth: 1, dash: dropping ? [] : [5, 4])))
        .contentShape(Rectangle())
        .onTapGesture { picking = true }
        .onDrop(of: [.fileURL], isTargeted: $dropping) { providers in
            for p in providers {
                _ = p.loadObject(ofClass: URL.self) { url, _ in
                    if let url { Task { @MainActor in store.addFiles([url]) } }
                }
            }
            return true
        }
        .animation(.snappy, value: dropping)
    }

    @ViewBuilder private var facts: some View {
        if store.facts.isEmpty {
            Text(query.isEmpty ? "NEXUS hasn't remembered anything yet (in this mode)." : "Nothing matches.")
                .font(.callout).foregroundStyle(.secondary)
        }
        ForEach(store.facts) { f in
            Card(padding: 10) {
                HStack(alignment: .top) {
                    if f.pinned { Image(systemName: "pin.fill").foregroundStyle(Theme.pink).font(.system(size: 10)) }
                    Text(f.content).font(.system(size: 12, design: .rounded)).textSelection(.enabled)
                    Spacer()
                    Button { store.fact("pin", f, query: query) } label: { Image(systemName: f.pinned ? "pin.slash" : "pin") }
                        .buttonStyle(.plain).foregroundStyle(.tertiary).help(f.pinned ? "Unpin" : "Pin")
                    Button { store.fact("delete", f, query: query) } label: { Image(systemName: "trash") }
                        .buttonStyle(.plain).foregroundStyle(.tertiary).help("Forget")
                }
            }
        }
    }
}

struct LibraryRow: View {
    let item: LibraryItem
    @Environment(NexusStore.self) private var store
    @State private var editing = false
    @State private var viewing = false
    @State private var confirmDelete = false
    @State private var title = ""
    @State private var tags = ""

    var body: some View {
        Card(padding: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Image(systemName: icon).font(.system(size: 16))
                        .foregroundStyle(item.status == "error" ? AnyShapeStyle(Theme.red) : AnyShapeStyle(Theme.accent))
                        .frame(width: 22)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title).font(.system(size: 12, weight: .semibold, design: .rounded)).lineLimit(1)
                        Text(subtitle).font(.system(size: 10)).foregroundStyle(item.status == "error" ? Theme.red : Color.secondary)
                            .lineLimit(2)
                    }
                    Spacer()
                    if item.status == "indexing" { ProgressView().controlSize(.small) }
                    Toggle("", isOn: Binding(get: { item.enabled }, set: { store.library("toggle", id: item.id, ["enabled": .bool($0)]) }))
                        .toggleStyle(.switch).controlSize(.mini).labelsHidden().help("Use in answers")
                    Menu {
                        Button("View contents") { viewing.toggle(); if viewing { store.library("view", id: item.id) } }
                        Button("Rename / tag…") { title = item.title; tags = item.tags.joined(separator: ", "); editing.toggle() }
                        Divider()
                        Button("Delete…", role: .destructive) { confirmDelete = true }
                    } label: { Image(systemName: "ellipsis.circle") }
                        .menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 22)
                }
                if !item.tags.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(item.tags, id: \.self) { t in
                            Text("#\(t)").font(.system(size: 10, weight: .medium)).foregroundStyle(Theme.violet)
                        }
                    }
                }
                if editing {
                    TextField("Name", text: $title).textFieldStyle(.roundedBorder)
                    TextField("Tags, comma-separated", text: $tags).textFieldStyle(.roundedBorder)
                    HStack {
                        Spacer()
                        PillButton(title: "Save", prominent: true) {
                            if title != item.title { store.library("rename", id: item.id, ["title": .string(title)]) }
                            store.library("tags", id: item.id, ["tags": .array(tags.split(separator: ",").map { .string(String($0)) })])
                            editing = false
                        }
                    }
                }
                if viewing {
                    ScrollView {
                        Text(store.libraryText?.id == item.id ? (store.libraryText?.text ?? "") : "loading…")
                            .font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
                    }
                    .frame(maxHeight: 200)
                }
            }
        }
        .opacity(item.enabled ? 1 : 0.55)
        .confirmationDialog("Delete “\(item.title)” and its index?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) { store.library("delete", id: item.id) }
        }
    }

    private var icon: String {
        switch item.kind {
        case "pdf": return "doc.richtext.fill"
        case "image": return "photo.fill"
        case "note": return "note.text"
        case "xlsx": return "tablecells.fill"
        default: return "doc.text.fill"
        }
    }

    private var subtitle: String {
        if item.status == "indexing" { return "indexing…" }
        if item.status == "error" { return item.error }
        let size = ByteCountFormatter.string(fromByteCount: Int64(item.size), countStyle: .file)
        return "\(item.kind) · \(size) · \(item.chunks) passages" + (item.enabled ? "" : " · off")
    }
}
