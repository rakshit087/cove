import SwiftUI
import CoveKit

struct VolumesView: View {
    let docker: any DockerAPI
    @State private var store: VolumesStore
    @State private var selection = Set<VolumeRow.ID>()
    @State private var sortOrder = [KeyPathComparator(\VolumeRow.name)]
    @State private var searchText = ""
    @State private var showCreate = false
    @State private var pendingDelete: [String] = []

    init(docker: any DockerAPI) {
        self.docker = docker
        _store = State(initialValue: VolumesStore(docker: docker))
    }

    private var rows: [VolumeRow] {
        var result = store.volumes
        let q = searchText.trimmingCharacters(in: .whitespaces).lowercased()
        if !q.isEmpty {
            result = result.filter { $0.name.lowercased().contains(q) || $0.project.lowercased().contains(q) || $0.driver.lowercased().contains(q) }
        }
        return result.sorted(using: sortOrder)
    }

    var body: some View {
        let rows = rows
        Group {
            if let error = store.loadError, !store.hasLoaded {
                LoadFailedView(what: "Volumes", message: error) { await store.load() }
            } else if !store.hasLoaded {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if store.volumes.isEmpty {
                ContentUnavailableView {
                    Label("No Volumes", systemImage: "externaldrive")
                } description: {
                    Text("Volumes hold container data that outlives the container.")
                } actions: {
                    Button("New Volume…") { showCreate = true }
                }
            } else if rows.isEmpty {
                ContentUnavailableView.search(text: searchText)
            } else {
                table(rows)
            }
        }
        // Fill the pane so the header bar stays on top when an empty state replaces the table.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle("Volumes")
        .navigationSubtitle(store.hasLoaded ? Fmt.count(rows.count, of: store.volumes.count, "volume") : "")
        .listHeader(text: $searchText, prompt: "Filter volumes") {
            Button { showCreate = true } label: { Label("New Volume…", systemImage: "plus") }
                .keyboardShortcut("n", modifiers: .command)
                .help("Create a volume (⌘N)")
            Button { Task { await store.load() } } label: { Label("Refresh", systemImage: "arrow.clockwise") }
                .keyboardShortcut("r", modifiers: .command)
                .help("Refresh volumes (⌘R)")
            Button { requestDelete(selection) } label: { Label("Delete", systemImage: "trash") }
                .disabled(selection.isEmpty)
                .help("Delete the selected volumes (⌘⌫)")
        }
        .sheet(isPresented: $showCreate) {
            CreateNameSheet(
                title: "New Volume", fieldLabel: "Name", placeholder: "my-volume",
                subtitle: "Volumes keep container data after the container is removed.",
                systemImage: "externaldrive.badge.plus",
                footnote: "Letters, numbers, underscore, dot and dash. Must start with a letter or number.",
                validate: { name in
                    VolumesStore.isValidName(name) ? nil : "Use letters, numbers, “_”, “.” or “-”, starting with a letter or number."
                },
                create: { try await store.create(name: $0) })
        }
        .confirmationDialog(deleteTitle, isPresented: Binding(get: { !pendingDelete.isEmpty }, set: { if !$0 { pendingDelete = [] } }),
                            titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                let names = pendingDelete
                selection.subtract(names)
                Task { await store.delete(names) }
            }
        } message: {
            Text("The data in the volume is permanently lost. Volumes used by a container cannot be deleted.")
        }
        .toolbar { VMToolbarItems() }
        .refreshOnDockerEvents(docker, types: ["volume"]) { await store.load() }
        .errorAlert("Volume Error", message: $store.errorMessage)
    }

    private var deleteTitle: String {
        pendingDelete.count == 1 ? "Delete volume “\(pendingDelete[0])”?" : "Delete \(pendingDelete.count) volumes?"
    }

    private func requestDelete(_ names: Set<VolumeRow.ID>) {
        pendingDelete = store.volumes.map(\.name).filter { names.contains($0) }
    }

    private func table(_ rows: [VolumeRow]) -> some View {
        Table(rows, selection: $selection, sortOrder: $sortOrder) {
            TableColumn("Name", value: \.name) { row in
                Text(row.name).lineLimit(1)
            }
            .width(min: 120, ideal: 200)
            TableColumn("Driver", value: \.driver) { row in
                Text(row.driver).foregroundStyle(.secondary)
            }
            .width(min: 60, ideal: 80)
            TableColumn("Compose Project", value: \.project) { row in
                Text(row.project.isEmpty ? "—" : row.project).foregroundStyle(.secondary).lineLimit(1)
            }
            .width(min: 100, ideal: 140)
            TableColumn("Created", value: \.created) { row in
                Text(row.hasCreated ? Fmt.relative(unixSeconds: Int64(row.created.timeIntervalSince1970)) : "—")
                    .foregroundStyle(.secondary)
            }
            .width(min: 80, ideal: 110)
            TableColumn("Mountpoint", value: \.mountpoint) { row in
                Text(row.mountpoint)
                    .font(Brand.Typography.code)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(row.mountpoint)
            }
            .width(min: 160, ideal: 300)
        }
        .onDeleteCommand { requestDelete(selection) }
        .contextMenu(forSelectionType: VolumeRow.ID.self) { ids in
            if let name = ids.first {
                Button("Copy Name", systemImage: "doc.on.doc") { Pasteboard.copy(name) }
                Divider()
                Button("Delete…", systemImage: "trash", role: .destructive) { requestDelete(ids) }
            }
        }
    }
}

#Preview("Volumes") {
    NavigationStack { VolumesView(docker: MockDocker()) }.frame(width: 860, height: 360)
}
