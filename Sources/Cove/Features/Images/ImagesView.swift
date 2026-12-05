import SwiftUI
import CoveKit

struct ImagesView: View {
    let docker: any DockerAPI
    @State private var store: ImagesStore
    @State private var selection = Set<ImageRow.ID>()
    @State private var sortOrder = [KeyPathComparator(\ImageRow.repository)]
    @State private var searchText = ""
    @State private var showPull = false
    @State private var hideDangling = false
    @State private var pendingDelete: PendingDelete?

    struct PendingDelete: Identifiable {
        let ids: [String]
        let force: Bool
        let label: String
        var id: String { ids.joined(separator: ",") + (force ? "!" : "") }
    }

    init(docker: any DockerAPI) {
        self.docker = docker
        _store = State(initialValue: ImagesStore(docker: docker))
    }

    private var rows: [ImageRow] {
        var result = store.images
        if hideDangling { result = result.filter { !$0.isDangling } }
        let q = searchText.trimmingCharacters(in: .whitespaces).lowercased()
        if !q.isEmpty {
            result = result.filter { $0.repository.lowercased().contains(q) || $0.tag.lowercased().contains(q) || $0.shortID.contains(q) }
        }
        return result.sorted(using: sortOrder)
    }

    var body: some View {
        let rows = rows
        Group {
            if let error = store.loadError, !store.hasLoaded {
                LoadFailedView(what: "Images", message: error) { await store.load() }
            } else if !store.hasLoaded {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if store.images.isEmpty {
                ContentUnavailableView {
                    Label("No Images", systemImage: "square.stack.3d.up")
                } description: {
                    Text("Images you pull or build will appear here.")
                } actions: {
                    Button("Pull Image…") { showPull = true }
                }
            } else if rows.isEmpty && searchText.trimmingCharacters(in: .whitespaces).isEmpty {
                // Only untagged images, and they are hidden.
                ContentUnavailableView {
                    Label("No Tagged Images", systemImage: "eye.slash")
                } description: {
                    Text("Untagged images are hidden.")
                } actions: {
                    Button("Show Untagged") { hideDangling = false }
                }
            } else if rows.isEmpty {
                ContentUnavailableView.search(text: searchText)
            } else {
                table(rows)
            }
        }
        // Fill the pane so the header bar stays on top when an empty state replaces the table.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle("Images")
        .navigationSubtitle(subtitle(rows))
        .listHeader(text: $searchText, prompt: "Filter images") {
            Button { showPull = true } label: { Label("Pull Image…", systemImage: "arrow.down.circle") }
                .keyboardShortcut("n", modifiers: .command)
                .help("Pull an image from a registry (⌘N)")
            HeaderToggle(isOn: $hideDangling, title: "Hide Untagged", systemImage: "eye.slash")
                .help(hideDangling ? "Show untagged images" : "Hide untagged (<none>) images")
            Button { Task { await store.load() } } label: { Label("Refresh", systemImage: "arrow.clockwise") }
                .keyboardShortcut("r", modifiers: .command)
                .help("Refresh images (⌘R)")
            Button { requestDelete(selection, force: false) } label: { Label("Delete", systemImage: "trash") }
                .disabled(selection.isEmpty)
                .help("Delete the selected images (⌘⌫)")
        }
        .sheet(isPresented: $showPull) {
            PullImageSheet(docker: docker) { Task { await store.load() } }
        }
        .toolbar { VMToolbarItems() }
        .confirmationDialog(deleteTitle, isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                            titleVisibility: .visible, presenting: pendingDelete) { pending in
            Button(pending.force ? "Force Delete" : "Delete", role: .destructive) {
                selection.subtract(pending.ids)
                Task { await store.delete(pending.ids, force: pending.force) }
            }
        } message: { pending in
            Text(pending.force
                 ? "Removes the image even if containers use it. This cannot be undone."
                 : "Images that containers use cannot be deleted without force. This cannot be undone.")
        }
        .refreshOnDockerEvents(docker, types: ["image"]) { await store.load() }
        .errorAlert("Image Error", message: $store.errorMessage)
    }

    private var deleteTitle: String {
        guard let p = pendingDelete else { return "Delete" }
        let what = p.ids.count == 1 ? "image “\(p.label)”" : "\(p.ids.count) images"
        return "\(p.force ? "Force delete" : "Delete") \(what)?"
    }

    private func requestDelete(_ ids: Set<ImageRow.ID>, force: Bool) {
        let chosen = store.images.filter { ids.contains($0.id) }
        guard !chosen.isEmpty else { return }
        pendingDelete = PendingDelete(ids: chosen.map(\.id), force: force, label: chosen[0].reference)
    }

    /// "4 images · 768 MB" under the title, or "2 of 4 images · 161 MB" while filtered.
    private func subtitle(_ rows: [ImageRow]) -> String {
        guard store.hasLoaded else { return "" }
        let total = rows.reduce(Int64(0)) { $0 + $1.size }
        let count = Fmt.count(rows.count, of: store.images.count, "image")
        return rows.isEmpty ? count : "\(count) · \(Fmt.bytes(total))"
    }

    private func table(_ rows: [ImageRow]) -> some View {
        Table(rows, selection: $selection, sortOrder: $sortOrder) {
            TableColumn("Repository", value: \.repository) { row in
                Text(row.repository).foregroundStyle(row.isDangling ? .secondary : .primary).lineLimit(1)
            }
            .width(min: 140, ideal: 220)
            TableColumn("Tag", value: \.tag) { row in
                Text(row.tag).foregroundStyle(row.isDangling ? .secondary : .primary).lineLimit(1)
            }
            .width(min: 60, ideal: 110)
            TableColumn("Image ID", value: \.shortID) { row in
                Text(row.shortID).font(Brand.Typography.code).foregroundStyle(.secondary)
            }
            .width(min: 100, ideal: 120)
            TableColumn("Created", value: \.created) { row in
                Text(Fmt.relative(unixSeconds: row.created)).foregroundStyle(.secondary)
            }
            .width(min: 70, ideal: 100)
            TableColumn("Size", value: \.size) { row in
                Text(Fmt.bytes(row.size)).monospacedDigit().foregroundStyle(.secondary)
            }
            .width(min: 70, ideal: 90)
            .alignment(.numeric)
            TableColumn("In Use", value: \.inUse) { row in
                Text(row.inUse == 0 ? "—" : "\(row.inUse)").monospacedDigit().foregroundStyle(.secondary)
            }
            .width(min: 50, ideal: 70)
            .alignment(.numeric)
        }
        .onDeleteCommand { requestDelete(selection, force: false) }
        .contextMenu(forSelectionType: ImageRow.ID.self) { ids in
            if let row = store.images.first(where: { ids.contains($0.id) }) {
                Button("Copy ID", systemImage: "doc.on.doc") { Pasteboard.copy(row.id) }
                if !row.isDangling { Button("Copy Tag", systemImage: "tag") { Pasteboard.copy(row.reference) } }
                Divider()
                Button("Delete…", systemImage: "trash", role: .destructive) { requestDelete(ids, force: false) }
                Button("Force Delete…", systemImage: "trash.slash", role: .destructive) { requestDelete(ids, force: true) }
            }
        }
    }
}

#Preview("Images") {
    NavigationStack { ImagesView(docker: MockDocker()) }.frame(width: 860, height: 420)
}
