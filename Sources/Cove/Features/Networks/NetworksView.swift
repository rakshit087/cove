import SwiftUI
import CoveKit

struct NetworksView: View {
    let docker: any DockerAPI
    @State private var store: NetworksStore
    @State private var selection = Set<NetworkRow.ID>()
    @State private var sortOrder = [KeyPathComparator(\NetworkRow.name)]
    @State private var searchText = ""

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
            if store.hasLoaded && store.networks.isEmpty {
                ContentUnavailableView("No Networks", systemImage: "network",
                                       description: Text("Networks connect containers to each other."))
            } else if store.hasLoaded && rows.isEmpty {
                ContentUnavailableView.search(text: searchText)
            } else {
                table(rows)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if store.hasLoaded && !store.networks.isEmpty {
                TableFooter(text: "\(rows.count) network\(rows.count == 1 ? "" : "s")")
            }
        }
        .navigationTitle("Networks")
        .searchable(text: $searchText, prompt: "Filter networks")
        .toolbar {
            ToolbarItem {
                Button { Task { await store.load() } } label: { Label("Refresh", systemImage: "arrow.clockwise") }
                    .keyboardShortcut("r", modifiers: .command)
                    .help("Refresh networks (⌘R)")
            }
        }
        .refreshOnDockerEvents(docker, types: ["network"]) { await store.load() }
        .errorAlert("Network Error", message: $store.errorMessage)
    }

    private func table(_ rows: [NetworkRow]) -> some View {
        Table(rows, selection: $selection, sortOrder: $sortOrder) {
            TableColumn("Name", value: \.name) { row in
                HStack(spacing: 6) {
                    if row.isBuiltIn {
                        Image(systemName: "lock.fill").foregroundStyle(.secondary)
                            .help("Built-in network; it cannot be deleted")
                    }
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
                    .font(.system(.body, design: .monospaced)).foregroundStyle(.secondary)
            }
            .width(min: 100, ideal: 140)
            TableColumn("Gateway", value: \.gateway) { row in
                Text(row.gateway.isEmpty ? "—" : row.gateway)
                    .font(.system(.body, design: .monospaced)).foregroundStyle(.secondary)
            }
            .width(min: 90, ideal: 120)
            TableColumn("Internal", value: \.internalSort) { row in
                if row.isInternal { Image(systemName: "checkmark").foregroundStyle(.secondary) }
            }
            .width(min: 50, ideal: 70)
        }
        .contextMenu(forSelectionType: NetworkRow.ID.self) { ids in
            if let row = store.networks.first(where: { ids.contains($0.id) }) {
                Button("Copy Name", systemImage: "doc.on.doc") { Pasteboard.copy(row.name) }
                Button("Copy ID", systemImage: "number") { Pasteboard.copy(row.id) }
            }
        }
    }
}

#Preview("Networks") {
    NavigationStack { NetworksView(docker: MockDocker()) }.frame(width: 860, height: 360)
}
