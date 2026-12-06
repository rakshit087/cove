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
    @State private var tab: ContainerDetailTab = .info
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let docker: any DockerAPI

    init(docker: any DockerAPI) {
        self.docker = docker
        _store = State(initialValue: ContainersStore(docker: docker))
    }

    var body: some View {
        @Bindable var store = store
        let layout = store.layout
        // Fixed-width list, a plain divider, then the detail pane, which takes the rest.
        HStack(spacing: 0) {
            containerList(layout)
                .overlay { emptyState(layout) }
                .listHeader(text: $store.query, prompt: "Search containers") { controls }
                .frame(width: Brand.Metrics.containerListWidth)
            Divider()
            detail(layout)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
            .navigationTitle("Containers")
            .screenSubtitle(subtitle, loaded: store.hasLoaded, for: .containers)
            .task { await store.run() }
            .task {
                // Dev aid for screenshots: COVE_SELECT=<container name> (or group:<project>)
                // preselects it; COVE_TAB=logs opens the Logs tab.
                let env = ProcessInfo.processInfo.environment
                guard let name = env["COVE_SELECT"], !name.isEmpty else { return }
                if env["COVE_TAB"] == "logs" { tab = .logs }
                while !store.hasLoaded && !Task.isCancelled { try? await Task.sleep(for: .milliseconds(200)) }
                store.selection = ContainersStore.isGroupSelection(name)
                    ? name : store.containers.first { $0.displayName == name }?.id
            }
            .background {
                // ⌘⌫ asks before deleting the selection; ⌘⌥⌫ deletes it without asking.
                Group {
                    Button("Delete…") { store.confirmDelete(selected) }
                        .keyboardShortcut(.delete, modifiers: .command)
                    Button("Delete Without Confirmation") { store.deleteNow(selected) }
                        .keyboardShortcut(.delete, modifiers: [.command, .option])
                }
                .disabled(selected.isEmpty)
                .frame(width: 0, height: 0).opacity(0).accessibilityHidden(true)
            }
            .alert("Container Error", isPresented: Binding(get: { store.errorMessage != nil },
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

    /// The selected group's pane, or the selected container's.
    @ViewBuilder
    private func detail(_ layout: ContainerLayout) -> some View {
        if let s = store.selection, ContainersStore.isGroupSelection(s), let g = group(for: s, in: layout) {
            ContainerGroupDetail(title: g.title, systemImage: g.symbol, containers: g.containers,
                                 docker: docker, store: store)
                .id(s)
        } else {
            ContainerDetailView(container: store.container(id: store.selection), docker: docker,
                                store: store, tab: $tab)
        }
    }

    private func group(for selection: String, in layout: ContainerLayout)
        -> (title: String, symbol: String, containers: [ContainerSummary])? {
        if selection == ContainersStore.groupSelection(Self.standaloneKey) {
            return layout.standalone.isEmpty ? nil : ("Standalone", "shippingbox", layout.standalone)
        }
        let key = String(selection.dropFirst(ContainersStore.groupSelectionPrefix.count))
        return layout.groups.first { $0.project == key }.map { ($0.project, "square.3.layers.3d", $0.containers) }
    }

    /// Row ids in list order (groups and visible containers), for ↑ / ↓.
    private func orderedIDs(_ layout: ContainerLayout) -> [String] {
        var ids: [String] = []
        for g in layout.groups {
            ids.append(ContainersStore.groupSelection(g.project))
            if expanded(g.project).wrappedValue { ids += g.containers.map(\.id) }
        }
        if !layout.standalone.isEmpty {
            if layout.groups.isEmpty { ids += layout.standalone.map(\.id) } else {
                ids.append(ContainersStore.groupSelection(Self.standaloneKey))
                if expanded(Self.standaloneKey).wrappedValue { ids += layout.standalone.map(\.id) }
            }
        }
        return ids
    }

    private func move(_ step: Int, in layout: ContainerLayout) {
        let ids = orderedIDs(layout)
        guard !ids.isEmpty else { return }
        let i = store.selection.flatMap { ids.firstIndex(of: $0) } ?? (step > 0 ? -1 : ids.count)
        store.selection = ids[max(0, min(ids.count - 1, i + step))]
    }

    // A plain stack in a scroll view, not a List: the List's table view rebuilt its rows when a
    // group opened or closed, so neither the rows nor the chevron animated. Rows draw the same
    // soft lime selection as the sidebar, and ↑ / ↓ move it.
    private func containerList(_ layout: ContainerLayout) -> some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(layout.groups) { group in
                    groupSection(key: group.project, title: group.project, systemImage: "square.3.layers.3d",
                                 containers: group.containers)
                }
                if !layout.standalone.isEmpty {
                    if layout.groups.isEmpty {
                        ForEach(layout.standalone) { row($0) }
                    } else {
                        groupSection(key: Self.standaloneKey, title: "Standalone", systemImage: "shippingbox",
                                     containers: layout.standalone)
                    }
                }
            }
            .padding(.vertical, 6)
        }
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(.downArrow) { move(1, in: layout); return .handled }
        .onKeyPress(.upArrow) { move(-1, in: layout); return .handled }
    }

    /// Collapse key for the standalone group; NUL keeps it apart from any compose project name.
    private static let standaloneKey = "\u{0}standalone"

    /// Content inset of a row from the list's edges; the selection pill sits 6 pt in.
    private static let rowInset: CGFloat = 16
    /// Extra space above and below each row, matching the spacing the old List had.
    private static let rowGap: CGFloat = 4

    private func row(_ c: ContainerSummary, indent: CGFloat = 0) -> some View {
        ContainerRow(container: c, isBusy: store.busy.contains(c.id), isSelected: store.selection == c.id,
                     onToggle: { store.toggle(c) }, onDelete: { store.confirmDelete([c]) })
            .padding(.leading, Self.rowInset + indent)
            .padding(.trailing, Self.rowInset)
            .padding(.vertical, Self.rowGap)
            .background(SelectionFill(isSelected: store.selection == c.id).padding(.horizontal, 6))
            .contentShape(Rectangle())
            .onTapGesture { store.selection = c.id }
            .accessibilityAddTraits(store.selection == c.id ? .isSelected : [])
            .contextMenu { ContainerContextMenu(container: c, store: store) }
    }

    /// Collapsible group: a header row, then its containers in a drawer that grows open below the
    /// header. Rows never move under the header: the drawer's edge reveals them while they fade
    /// in one after another; closing fades them together and shuts the drawer.
    private func groupSection(key: String, title: String, systemImage: String,
                              containers: [ContainerSummary]) -> some View {
        let open = expanded(key)
        let selected = store.selection == ContainersStore.groupSelection(key)
        return VStack(spacing: 0) {
            HStack(spacing: 6) {
                Button {
                    if reduceMotion {
                        open.wrappedValue.toggle()  // height changes at once; rows fade (below)
                    } else {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.9)) { open.wrappedValue.toggle() }
                    }
                } label: {
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
                        .rotationEffect(.degrees(open.wrappedValue ? 90 : 0))
                        .foregroundStyle(.secondary).frame(width: 14, height: Brand.Metrics.listRowContent)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(open.wrappedValue ? "Collapse \(title)" : "Expand \(title)")
                ContainerGroupHeader(title: title, systemImage: systemImage, containers: containers, store: store)
            }
            // Same height as a container row, content centred, equal space above and below,
            // so the selection pill sits evenly around it.
            .frame(minHeight: Brand.Metrics.listRowContent)
            .padding(.vertical, Brand.Metrics.listRowPaddingV)
            .padding(.horizontal, Self.rowInset)
            .padding(.vertical, Self.rowGap)
            .background(SelectionFill(isSelected: selected).padding(.horizontal, 6))
            .contentShape(Rectangle())
            // Selecting a group shows its containers and added-up stats on the right.
            .onTapGesture { store.selection = ContainersStore.groupSelection(key) }
            .accessibilityAddTraits(selected ? .isSelected : [])

            // The drawer: always laid out, its height clipped to 0 while closed, so the rows stay
            // put and the drawer's bottom edge reveals them.
            VStack(spacing: 0) {
                ForEach(Array(containers.enumerated()), id: \.element.id) { index, c in
                    row(c, indent: 20)
                        .opacity(open.wrappedValue ? 1 : 0)
                        .scaleEffect(open.wrappedValue || reduceMotion ? 1 : 0.98, anchor: .top)
                        .animation(rowAnimation(index, opening: open.wrappedValue), value: open.wrappedValue)
                }
            }
            .frame(height: open.wrappedValue ? nil : 0, alignment: .top)
            .clipped()
            .allowsHitTesting(open.wrappedValue)
            .accessibilityHidden(!open.wrappedValue)
        }
    }

    /// Opening: each row fades in a little after the one above. Closing: all fade out together,
    /// quickly. Reduce Motion: a plain fade.
    private func rowAnimation(_ index: Int, opening: Bool) -> Animation {
        if reduceMotion { return .easeInOut(duration: 0.15) }
        if !opening { return .easeOut(duration: 0.12) }
        return .spring(response: 0.28, dampingFraction: 0.9).delay(Double(min(index, 6)) * 0.025)
    }

    private func expanded(_ project: String) -> Binding<Bool> {
        Binding(get: { !store.collapsedProjects.contains(project) },
                set: { if $0 { store.collapsedProjects.remove(project) } else { store.collapsedProjects.insert(project) } })
    }

    @ViewBuilder
    private func emptyState(_ layout: ContainerLayout) -> some View {
        if let error = store.loadError, !store.hasLoaded {
            LoadFailedView(what: "Containers", message: error) { await store.refresh() }
        } else if !store.hasLoaded {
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

    /// "3 of 4 running" under the title; empty until the first load.
    private var subtitle: String {
        guard store.hasLoaded else { return "" }
        let total = store.containers.count
        let running = store.containers.filter(\.isRunning).count
        if total == 0 { return "No containers" }
        return running == 0 ? "None running" : "\(running) of \(total) running"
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
                Divider()
                Toggle("Show Stopped Containers", isOn: Bindable(store).showStopped)
            } label: {
                Label("View Options", systemImage: "line.3.horizontal.decrease")
            }
            .modifier(HeaderMenuStyle())
            .help("Sort and filter containers")

            Button { Task { await store.refresh() } } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
            .keyboardShortcut("r", modifiers: .command)
            .help("Refresh (⌘R)")
        }
    }
}

#Preview {
    ContainersView(docker: MockDocker())
        .frame(width: 900, height: 560)
}
