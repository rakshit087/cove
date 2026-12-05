import SwiftUI
import CoveKit

struct NetworksView: View {
    let docker: any DockerAPI
    @State private var store: NetworksStore
    @State private var selection = Set<NetworkRow.ID>()
    @State private var sortOrder = [KeyPathComparator(\NetworkRow.name)]
    @State private var searchText = ""
    @State private var showCreate = false
    @State private var pendingDelete: [NetworkRow] = []

    init(docker: any DockerAPI) {
        self.docker = docker
        _store = State(initialValue: NetworksStore(docker: docker))
    }

    private var rows: [NetworkRow] {
        var result = store.networks
        let q = searchText.trimmingCharacters(in: .whitespaces).lowercased()
        if !q.isEmpty {
            result = result.filter { $0.name.lowercased().contains(q) || $0.driver.lowercased().contains(q) || $0.subnet.contains(q) }
        }
        return result.sorted(using: sortOrder)
    }

    var body: some View {
        let rows = rows
        Group {
            if let error = store.loadError, !store.hasLoaded {
                LoadFailedView(what: "Networks", message: error) { await store.load() }
            } else if !store.hasLoaded {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if store.networks.isEmpty {
                ContentUnavailableView {
                    Label("No Networks", systemImage: "network")
                } description: {
                    Text("Networks connect containers to each other.")
                } actions: {
                    Button("New Network…") { showCreate = true }
                }
            } else if rows.isEmpty {
                ContentUnavailableView.search(text: searchText)
            } else {
                table(rows)
            }
        }
        // Fill the pane so the header bar stays on top when an empty state replaces the table.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle("Networks")
        .navigationSubtitle(store.hasLoaded ? Fmt.count(rows.count, of: store.networks.count, "network") : "")
        .listHeader(text: $searchText, prompt: "Filter networks") {
            Button { showCreate = true } label: { Label("New Network…", systemImage: "plus") }
                .keyboardShortcut("n", modifiers: .command)
                .help("Create a network (⌘N)")
            Button { Task { await store.load() } } label: { Label("Refresh", systemImage: "arrow.clockwise") }
                .keyboardShortcut("r", modifiers: .command)
                .help("Refresh networks (⌘R)")
            Button { requestDelete(selection) } label: { Label("Delete", systemImage: "trash") }
                .disabled(!canDelete(selection))
                .help(deleteHelp)
        }
        .sheet(isPresented: $showCreate) {
            CreateNameSheet(
                title: "New Network", fieldLabel: "Name", placeholder: "my-network",
                subtitle: "Containers on the same network can reach each other by name.",
                systemImage: "network",
                footnote: "Creates a bridge network. Use letters, numbers, underscore, dot and dash.",
                validate: { name in
                    NetworksStore.isValidName(name) ? nil : "Use letters, numbers, “_”, “.” or “-”, starting with a letter or number."
                },
                create: { try await store.create(name: $0) })
        }
        .confirmationDialog(deleteTitle, isPresented: Binding(get: { !pendingDelete.isEmpty }, set: { if !$0 { pendingDelete = [] } }),
                            titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                let targets = pendingDelete
                selection.subtract(targets.map(\.id))
                Task { await store.delete(targets) }
            }
        } message: {
            Text("Networks that containers are connected to cannot be deleted.")
        }
        .toolbar { VMToolbarItems() }
        .refreshOnDockerEvents(docker, types: ["network"]) { await store.load() }
        .errorAlert("Network Error", message: $store.errorMessage)
    }

    private var selectedRows: [NetworkRow] { store.networks.filter { selection.contains($0.id) } }

    private func canDelete(_ ids: Set<NetworkRow.ID>) -> Bool {
        let chosen = store.networks.filter { ids.contains($0.id) }
        return !chosen.isEmpty && chosen.contains { !$0.isBuiltIn }
    }

    private var deleteHelp: String {
        let chosen = selectedRows
        if !chosen.isEmpty && chosen.allSatisfy(\.isBuiltIn) { return "Built-in networks (bridge, host, none) cannot be deleted" }
        return "Delete the selected networks"
    }

    private var deleteTitle: String {
        pendingDelete.count == 1 ? "Delete network “\(pendingDelete[0].name)”?" : "Delete \(pendingDelete.count) networks?"
    }

    private func requestDelete(_ ids: Set<NetworkRow.ID>) {
        pendingDelete = store.networks.filter { ids.contains($0.id) && !$0.isBuiltIn }
    }

    private func table(_ rows: [NetworkRow]) -> some View {
        Table(rows, selection: $selection, sortOrder: $sortOrder) {
            TableColumn("Name", value: \.name) { row in
                HStack(spacing: 6) {
                    // Fixed slot, empty for user networks, so every name starts at the same x.
                    Image(systemName: "lock.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(width: Brand.Metrics.leadingSlot)
                        .opacity(row.isBuiltIn ? 1 : 0)
                        .help(row.isBuiltIn ? "Built-in network; it cannot be deleted" : "")
                        .accessibilityLabel(row.isBuiltIn ? "Built-in" : "")
                        .accessibilityHidden(!row.isBuiltIn)
                    Text(row.name).lineLimit(1)
                }
            }
            .width(min: 120, ideal: 200)
            TableColumn("Driver", value: \.driver) { row in
                Text(row.driver).foregroundStyle(.secondary)
            }
            .width(min: 60, ideal: 80)
            TableColumn("Scope", value: \.scope) { row in
                Text(row.scope).foregroundStyle(.secondary)
            }
            .width(min: 50, ideal: 70)
            TableColumn("Subnet", value: \.subnet) { row in
                Text(row.subnet.isEmpty ? "—" : row.subnet)
                    .font(Brand.Typography.code).foregroundStyle(.secondary)
            }
            .width(min: 100, ideal: 140)
            TableColumn("Gateway", value: \.gateway) { row in
                Text(row.gateway.isEmpty ? "—" : row.gateway)
                    .font(Brand.Typography.code).foregroundStyle(.secondary)
            }
            .width(min: 90, ideal: 120)
            TableColumn("Internal", value: \.internalSort) { row in
                // Text on every row, so the column never looks empty or broken.
                Text(row.isInternal ? "Yes" : "No").foregroundStyle(.secondary)
            }
            .width(min: 50, ideal: 70)
        }
        .onDeleteCommand { requestDelete(selection) }
        .contextMenu(forSelectionType: NetworkRow.ID.self) { ids in
            if let row = store.networks.first(where: { ids.contains($0.id) }) {
                Button("Copy Name", systemImage: "doc.on.doc") { Pasteboard.copy(row.name) }
                Button("Copy ID", systemImage: "number") { Pasteboard.copy(row.id) }
                Divider()
                Button("Delete…", systemImage: "trash", role: .destructive) { requestDelete(ids) }
                    .disabled(!canDelete(ids))
                    .help(canDelete(ids) ? "Delete the network" : "Built-in networks cannot be deleted")
            }
        }
    }
}

#Preview("Networks") {
    NavigationStack { NetworksView(docker: MockDocker()) }.frame(width: 860, height: 360)
}
