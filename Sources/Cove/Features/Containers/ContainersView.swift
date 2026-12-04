import SwiftUI
import CoveKit

struct ContainersView: View {
    let docker: any DockerAPI

    var body: some View {
        // Rebuild the store when the Docker client changes (profile switch).
        ContainersScreen(docker: docker).id(ObjectIdentifier(docker))
    }
}

private struct ContainersScreen: View {
    @State private var store: ContainersStore
    @AppStorage("showContainerInspector") private var showInspector = true
    private let docker: any DockerAPI

    init(docker: any DockerAPI) {
        self.docker = docker
        _store = State(initialValue: ContainersStore(docker: docker))
    }

    var body: some View {
        @Bindable var store = store
        let layout = store.layout
        containerList(layout)
            .overlay { emptyState(layout) }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if store.hasLoaded && !store.containers.isEmpty { TableFooter(text: footerText) }
            }
            .listHeader(text: $store.query, prompt: "Search containers") { controls }
            .navigationTitle("Containers")
            .inspector(isPresented: $showInspector) {
                ContainerDetailView(container: store.container(id: store.selection), docker: docker, store: store)
                    .inspectorColumnWidth(min: 280, ideal: 380, max: 700)
            }
            .task { await store.run() }
            .background {
                // ⌘⌥⌫: delete the selection without confirmation.
                Button("Delete Without Confirmation") { store.deleteNow(selected) }
                    .keyboardShortcut(.delete, modifiers: [.command, .option])
                    .disabled(selected.isEmpty)
                    .frame(width: 0, height: 0).opacity(0).accessibilityHidden(true)
            }
            .toolbar { VMToolbarItems() }
            .alert("Docker Error", isPresented: Binding(get: { store.errorMessage != nil },
                                                        set: { if !$0 { store.errorMessage = nil } })) {
                Button("OK") { store.errorMessage = nil }
            } message: { Text(store.errorMessage ?? "") }
            .confirmationDialog(store.pendingDelete?.title ?? "", isPresented: Binding(get: { store.pendingDelete != nil },
                                                                                     set: { if !$0 { store.pendingDelete = nil } }),
                                titleVisibility: .visible, presenting: store.pendingDelete) { req in
                Button("Delete", role: .destructive) { store.run(.remove, req.ids) }
                Button("Cancel", role: .cancel) {}
            } message: { _ in Text("Running containers are force-removed. This cannot be undone.") }
    }

    private func containerList(_ layout: ContainerLayout) -> some View {
        @Bindable var store = store
        return List(selection: $store.selection) {
            ForEach(layout.groups) { group in
                DisclosureGroup(isExpanded: expanded(group.project)) {
                    ForEach(group.containers) { row($0) }
                } label: {
                    ContainerGroupHeader(title: group.project, containers: group.containers, store: store)
                }
            }
            if !layout.standalone.isEmpty {
                if layout.groups.isEmpty {
                    ForEach(layout.standalone) { row($0) }
                } else {
                    // Same shape as a compose group, so rows line up under one indent.
                    DisclosureGroup(isExpanded: expanded(Self.standaloneKey)) {
                        ForEach(layout.standalone) { row($0) }
                    } label: {
                        ContainerGroupHeader(title: "Standalone", systemImage: "shippingbox",
                                             containers: layout.standalone, store: store)
                    }
                }
            }
        }
        .listStyle(.inset)
    }

    /// Collapse key for the standalone group; NUL keeps it apart from any compose project name.
    private static let standaloneKey = "\u{0}standalone"

    private func row(_ c: ContainerSummary) -> some View {
        ContainerRow(container: c, isBusy: store.busy.contains(c.id), isSelected: store.selection == c.id,
                     onToggle: { store.toggle(c) }, onDelete: { store.confirmDelete([c]) })
            .tag(c.id)
            .contextMenu { ContainerContextMenu(container: c, store: store) }
    }

    private func expanded(_ project: String) -> Binding<Bool> {
        Binding(get: { !store.collapsedProjects.contains(project) },
                set: { if $0 { store.collapsedProjects.remove(project) } else { store.collapsedProjects.insert(project) } })
    }

    @ViewBuilder
    private func emptyState(_ layout: ContainerLayout) -> some View {
        if !store.hasLoaded {
            ProgressView()
        } else if layout.isEmpty {
            if !store.query.trimmingCharacters(in: .whitespaces).isEmpty {
                ContentUnavailableView.search(text: store.query)
            } else if store.containers.isEmpty {
                ContentUnavailableView("No Containers", systemImage: "shippingbox",
                                       description: Text("Containers you create will appear here."))
            } else {
                ContentUnavailableView {
                    Label("No Running Containers", systemImage: "shippingbox")
                } description: {
                    Text("Stopped containers are hidden.")
                } actions: {
                    Button("Show Stopped") { store.showStopped = true }
                }
            }
        }
    }

    private var footerText: String {
        let total = store.containers.count
        let running = store.containers.filter(\.isRunning).count
        return "\(total) container\(total == 1 ? "" : "s"), \(running) running"
    }

    private var selected: [ContainerSummary] { store.container(id: store.selection).map { [$0] } ?? [] }

    /// Sort, filter, refresh and delete, shown next to the search field.
    @ViewBuilder
    private var controls: some View {
        Group {
            Menu {
                Picker("Sort By", selection: Bindable(store).sort) {
                    ForEach(ContainerSort.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.inline)
            } label: {
                Label("Sort", systemImage: "arrow.up.arrow.down")
            }
            .help("Sort containers")

            HeaderToggle(isOn: Bindable(store).showStopped, title: "Show Stopped", systemImage: "eye")
            .help("Show stopped containers")

            Button { Task { await store.refresh() } } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
            .keyboardShortcut("r", modifiers: .command)
            .help("Refresh (⌘R)")

            Button { store.confirmDelete(selected) } label: {
                Label("Delete", systemImage: "trash")
            }
            .keyboardShortcut(.delete, modifiers: .command)
            .disabled(selected.isEmpty)
            .help("Delete selected container (⌘⌫)")

            HeaderToggle(isOn: $showInspector, title: "Inspector", systemImage: "sidebar.right")
                .keyboardShortcut("i", modifiers: [.command, .option])
                .help(showInspector ? "Hide the inspector (⌥⌘I)" : "Show the inspector (⌥⌘I)")
        }
    }
}

#Preview {
    ContainersView(docker: MockDocker())
        .frame(width: 900, height: 560)
}
