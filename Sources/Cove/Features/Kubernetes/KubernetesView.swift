import SwiftUI
import CoveKit

/// Kubernetes screen for the selected profile: turn k3s on or off, then browse pods, deployments and
/// services across namespaces with a list on the left and the selection's details on the right.
struct KubernetesView: View {
    let colima: any ColimaControlling
    let profile: String
    let kube: any KubernetesAPI

    var body: some View {
        // Fresh state when the profile (and so the kubectl context) changes.
        KubernetesScreen(colima: colima, profile: profile, kube: kube).id(kube.context)
    }
}

private struct KubernetesScreen: View {
    @State private var store: KubernetesStore
    @AppStorage("kubernetesListWidth") private var listWidth = KubernetesScreen.defaultListWidth

    init(colima: any ColimaControlling, profile: String, kube: any KubernetesAPI) {
        _store = State(initialValue: KubernetesStore(colima: colima, profile: profile, kube: kube))
    }

    var body: some View {
        content
            .navigationTitle("Kubernetes")
            .screenSubtitle(subtitle, loaded: store.state != .checking, for: .kubernetes)
            .task { await store.run() }
            .errorAlert("Kubernetes Error", message: Bindable(store).errorMessage)
            .confirmationDialog(store.confirmation?.title ?? "",
                                isPresented: Binding(get: { store.confirmation != nil },
                                                     set: { if !$0 { store.confirmation = nil } }),
                                titleVisibility: .visible, presenting: store.confirmation) { c in
                Button(c.actionTitle, role: c.isDestructive ? .destructive : nil) { store.confirm(c) }
                Button("Cancel", role: .cancel) {}
            } message: { c in Text(c.message) }
            .sheet(item: Bindable(store).scaling) { d in
                ScaleDeploymentSheet(deployment: d) { store.scale(d, to: $0) }
            }
    }

    @ViewBuilder
    private var content: some View {
        switch store.state {
        case .checking:
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        case .kubectlMissing:
            KubectlMissingView()
        case .disabled:
            KubernetesOffView { store.ask(.enable) }
        case .enabling:
            KubernetesProgressView(title: "Turning On Kubernetes…",
                                   detail: "Colima is installing and starting k3s. The first time takes a minute or two.",
                                   log: store.enableLog)
        case .disabling:
            KubernetesProgressView(title: "Turning Off Kubernetes…", detail: "Stopping k3s.", log: [])
        case .starting:
            KubernetesProgressView(title: "Starting Kubernetes…",
                                   detail: "Waiting for the API server to answer.", log: [])
        case .ready:
            browser
        }
    }

    // MARK: List and detail

    private var browser: some View {
        @Bindable var store = store
        return GeometryReader { geo in
            let range = Self.listWidthRange(total: geo.size.width)
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    tabPicker
                    list
                        .overlay { emptyState }
                }
                // Same search bar and controls, in the same place, as Containers.
                .listHeader(text: $store.query, prompt: "Search \(store.tab.title.lowercased())") { controls }
                .frame(width: min(max(listWidth, range.lowerBound), range.upperBound))
                SplitDivider(width: $listWidth, range: range, defaultWidth: Self.defaultListWidth)
                detail
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onChange(of: store.tab) { store.selection = nil }
    }

    /// Pods / Deployments / Services: a standard segmented control, left-aligned under the search row.
    private var tabPicker: some View {
        Picker("Show", selection: Bindable(store).tab) {
            ForEach(KubernetesTab.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
        .help("Choose what to list")
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Brand.Metrics.barPaddingH)
        .padding(.bottom, Brand.Metrics.barPaddingV)
    }

    private func count(_ tab: KubernetesTab) -> Int {
        switch tab {
        case .pods: store.visiblePods.count
        case .deployments: store.visibleDeployments.count
        case .services: store.visibleServices.count
        }
    }

    // No List selection: the system highlight is blue and ignores the app tint. Rows draw the
    // same soft lime as the sidebar, and ↑ / ↓ move it.
    private var list: some View {
        List {
            switch store.tab {
            case .pods:
                ForEach(store.visiblePods) { p in
                    row(p.id) { PodRow(pod: p, showNamespace: store.namespace == nil, isBusy: store.busy.contains(p.id)) }
                        .contextMenu { PodMenu(pod: p, store: store) }
                }
            case .deployments:
                ForEach(store.visibleDeployments) { d in
                    row(d.id) {
                        DeploymentRow(deployment: d, showNamespace: store.namespace == nil,
                                      isBusy: store.busy.contains(d.id))
                    }
                    .contextMenu { DeploymentMenu(deployment: d, store: store) }
                }
            case .services:
                ForEach(store.visibleServices) { s in
                    row(s.id) { ServiceRow(service: s, showNamespace: store.namespace == nil) }
                        .contextMenu { ServiceMenu(service: s, store: store) }
                }
            }
        }
        .listStyle(.inset)
        .listRowSeparator(.hidden)
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(.downArrow) { move(1); return .handled }
        .onKeyPress(.upArrow) { move(-1); return .handled }
    }

    private func row<Content: View>(_ id: String, @ViewBuilder content: () -> Content) -> some View {
        content()
            .contentShape(Rectangle())
            .onTapGesture { store.selection = id }
            .listRowBackground(SelectionFill(isSelected: store.selection == id).padding(.horizontal, 6))
            .accessibilityAddTraits(store.selection == id ? .isSelected : [])
            .listRowSeparator(.hidden)
    }

    private var orderedIDs: [String] {
        switch store.tab {
        case .pods: store.visiblePods.map(\.id)
        case .deployments: store.visibleDeployments.map(\.id)
        case .services: store.visibleServices.map(\.id)
        }
    }

    private func move(_ step: Int) {
        let ids = orderedIDs
        guard !ids.isEmpty else { return }
        let i = store.selection.flatMap { ids.firstIndex(of: $0) } ?? (step > 0 ? -1 : ids.count)
        store.selection = ids[max(0, min(ids.count - 1, i + step))]
    }

    @ViewBuilder
    private var detail: some View {
        switch store.tab {
        case .pods:
            if let p = store.pod(id: store.selection) {
                PodDetailView(pod: p, store: store).id(p.id)
            } else {
                KubernetesOverview(store: store)
            }
        case .deployments:
            if let d = store.deployment(id: store.selection) {
                DeploymentDetailView(deployment: d, store: store).id(d.id)
            } else {
                KubernetesOverview(store: store)
            }
        case .services:
            if let s = store.service(id: store.selection) {
                ServiceDetailView(service: s, store: store).id(s.id)
            } else {
                KubernetesOverview(store: store)
            }
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if let error = store.loadError, !store.hasLoaded || orderedIDs.isEmpty {
            LoadFailedView(what: store.tab.title, message: error) { await store.loadLists() }
        } else if !store.hasLoaded {
            ProgressView()
        } else if orderedIDs.isEmpty {
            if !store.query.trimmingCharacters(in: .whitespaces).isEmpty {
                ContentUnavailableView.search(text: store.query)
            } else {
                ContentUnavailableView {
                    Label("No \(store.tab.title)", systemImage: store.tab.symbol)
                } description: {
                    Text(emptyDescription)
                } actions: {
                    if store.namespace == nil, store.hideSystem {
                        Button("Show System Namespaces") { store.hideSystem = false }
                    }
                }
            }
        }
    }

    private var emptyDescription: String {
        if let ns = store.namespace { return "There are no \(store.tab.rawValue) in \(ns)." }
        return store.hideSystem
            ? "There are no \(store.tab.rawValue) outside the system namespaces."
            : "There are no \(store.tab.rawValue) in this cluster."
    }

    /// Namespace filter, refresh, and the cluster menu, next to the search field.
    @ViewBuilder
    private var controls: some View {
        Menu {
            Picker("Namespace", selection: Bindable(store).namespace) {
                Text("All Namespaces").tag(String?.none)
                Divider()
                ForEach(store.namespaces) { ns in Text(ns.name).tag(Optional(ns.name)) }
            }
            .pickerStyle(.inline)
            Divider()
            Toggle("Hide System Namespaces", isOn: Bindable(store).hideSystem)
                .disabled(store.namespace != nil)
        } label: {
            Label("Namespace", systemImage: store.namespace == nil
                  ? "square.grid.2x2" : "square.grid.2x2.fill")
        }
        .modifier(HeaderMenuStyle())
        .help("Namespace: \(store.namespace ?? "All")")

        Button { Task { await store.loadLists() } } label: {
            Label("Refresh", systemImage: "arrow.clockwise")
        }
        .keyboardShortcut("r", modifiers: .command)
        .help("Refresh (⌘R)")

        Menu {
            Button("Copy kubectl Context Name") { Pasteboard.copy(store.kube.context) }
            Divider()
            Button("Turn Off Kubernetes…", role: .destructive) { store.ask(.disable) }
        } label: {
            Label("Cluster", systemImage: "ellipsis")
        }
        .modifier(HeaderMenuStyle())
        .help("Cluster actions")
    }

    private var subtitle: String {
        switch store.state {
        case .ready:
            let ns = store.namespace ?? "All namespaces"
            return "\(Fmt.count(count(store.tab), store.tab.noun)) · \(ns)"
        case .disabled: return "Off"
        case .kubectlMissing: return "kubectl not installed"
        case .enabling, .starting: return "Starting"
        case .disabling: return "Stopping"
        case .checking: return ""
        }
    }

    static let defaultListWidth: Double = 380
    static let minListWidth: Double = 300
    static let minDetailWidth: Double = 360

    static func listWidthRange(total: Double) -> ClosedRange<Double> {
        minListWidth...max(minListWidth, total - minDetailWidth - 1)
    }
}

// MARK: - Cluster states

/// k3s is off for this profile.
private struct KubernetesOffView: View {
    let turnOn: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("Kubernetes Is Off", systemImage: "helm")
        } description: {
            Text("Colima can run a single-node k3s cluster inside this VM. Turn it on to see pods, deployments and services here.")
        } actions: {
            Button("Turn On Kubernetes…", action: turnOn)
                .buttonStyle(.borderedProminent)
                .tint(Brand.accent)
                .controlSize(.large)
        }
    }
}

private struct KubectlMissingView: View {
    var body: some View {
        ContentUnavailableView {
            Label("kubectl Not Found", systemImage: "terminal")
        } description: {
            Text("Cove talks to the cluster with kubectl. Install it, then come back to this screen.")
        } actions: {
            HStack(spacing: 6) {
                Text("brew install kubectl").font(Brand.Typography.code).textSelection(.enabled)
                CopyButton(value: "brew install kubectl", help: "Copy command")
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: Brand.Metrics.cornerRadius))
        }
    }
}

/// Spinner, explanation, and the command's output while k3s turns on or off.
private struct KubernetesProgressView: View {
    let title: String
    let detail: String
    let log: [String]

    var body: some View {
        VStack(spacing: 14) {
            ProgressView().controlSize(.large)
            Text(title).font(.title2.weight(.semibold))
            Text(detail).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            if !log.isEmpty {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 1) {
                            ForEach(Array(log.enumerated()), id: \.offset) { i, line in
                                Text(line).font(Brand.Typography.codeSmall).foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading).id(i)
                            }
                        }
                        .padding(10)
                    }
                    .frame(maxWidth: 520, maxHeight: 180)
                    .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: Brand.Metrics.cornerRadius))
                    .onChange(of: log.count) { proxy.scrollTo(log.count - 1, anchor: .bottom) }
                }
            }
        }
        .padding(Brand.Metrics.sheetPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

#Preview("Ready") {
    KubernetesView(colima: MockColima(kubernetesProfiles: ["default"]), profile: "default", kube: MockKubernetes())
        .frame(width: 1000, height: 620)
}

#Preview("Off") {
    KubernetesView(colima: MockColima(), profile: "default", kube: MockKubernetes())
        .frame(width: 1000, height: 620)
}
