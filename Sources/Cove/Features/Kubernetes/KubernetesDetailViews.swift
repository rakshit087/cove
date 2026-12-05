import SwiftUI
import CoveKit

/// Grid of stat cards, wrapping like the container stat cards.
private struct CardGrid<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: Brand.Metrics.statCardMinWidth),
                                     spacing: Brand.Metrics.statCardSpacing)],
                  spacing: Brand.Metrics.statCardSpacing) { content }
    }
}

/// Icon tile, name and subtitle, with the object's actions on the right.
private struct DetailHeader<Icon: View, Actions: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder let icon: Icon
    @ViewBuilder let actions: Actions

    var body: some View {
        HStack(spacing: 10) {
            icon
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.headline).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            HStack(spacing: 2) { actions }
                .modifier(PanelControlStyle(size: .regular))
        }
        .padding(.horizontal, Brand.Metrics.detailPaddingH)
        .padding(.vertical, Brand.Metrics.detailPaddingV)
    }
}

/// A pod as a compact line: status dot, name, status. Used in deployment and service details.
private struct PodLine: View {
    let pod: K8sPod
    var body: some View {
        LabeledContent {
            Text("\(pod.statusText) · \(pod.readyText)")
                .foregroundStyle(pod.health == .failed ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
        } label: {
            HStack(spacing: 6) {
                StatusDot(state: pod.health.dotState)
                Text(pod.name).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
            }
        }
    }
}

// MARK: - Pod

enum PodDetailTab: String, CaseIterable, Identifiable {
    case info = "Info", logs = "Logs"
    var id: String { rawValue }
}

struct PodDetailView: View {
    let pod: K8sPod
    let store: KubernetesStore
    @State private var tab: PodDetailTab = .info

    var body: some View {
        VStack(spacing: 0) {
            Picker("View", selection: $tab) {
                ForEach(PodDetailTab.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().controlSize(.large).fixedSize()
            .frame(maxWidth: .infinity)
            .padding(.vertical, Brand.Metrics.barPaddingV)
            Divider()
            header
            Divider()
            switch tab {
            case .info: info
            case .logs: PodLogsView(pod: pod, kube: store.kube)
            }
        }
    }

    private var header: some View {
        DetailHeader(title: pod.name, subtitle: "\(pod.namespace) · \(pod.statusText)") {
            K8sIconTile(symbol: KubernetesTab.pods.symbol, state: pod.health.dotState, size: 32)
        } actions: {
            if store.busy.contains(pod.id) {
                ProgressView().controlSize(.small).frame(width: 24, height: 20)
            } else {
                if pod.isManaged {
                    Button { store.ask(.restartPod(pod)) } label: { Label("Restart", systemImage: "arrow.clockwise") }
                        .help("Delete the pod so its \(pod.ownerKind ?? "controller") starts a new one")
                }
                Button { store.ask(.deletePod(pod)) } label: { Label("Delete", systemImage: "trash") }
                    .help("Delete the pod")
            }
        }
    }

    private var info: some View {
        Form {
            Section {
                CardGrid {
                    StatCard(symbol: "heart.text.square", title: "Status", value: pod.statusText,
                             detail: pod.phase == pod.statusText ? nil : "Phase: \(pod.phase)")
                    StatCard(symbol: "checkmark.circle", title: "Ready", value: pod.readyText, detail: "containers")
                    StatCard(symbol: "arrow.counterclockwise", title: "Restarts", value: "\(pod.restarts)")
                    StatCard(symbol: "clock", title: "Age", value: K8sFormat.age(pod.createdAt),
                             detail: K8sFormat.date(pod.createdAt))
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
            Section("General") {
                LabeledContent("Namespace", value: pod.namespace)
                LabeledContent("Node", value: pod.node ?? "Not scheduled")
                LabeledContent("Pod IP") {
                    Text(pod.podIP ?? "—").font(Brand.Typography.code).textSelection(.enabled)
                }
                LabeledContent("Controlled By",
                               value: pod.ownerKind.map { "\($0) \(pod.ownerName ?? "")" } ?? "None")
            }
            Section("Containers") {
                ForEach(pod.containers, id: \.name) { c in
                    LabeledContent {
                        VStack(alignment: .trailing, spacing: 1) {
                            Text(c.reason ?? c.state?.capitalized ?? "Unknown")
                                .foregroundStyle(c.ready ? AnyShapeStyle(.secondary) : AnyShapeStyle(.orange))
                            if c.restartCount > 0 {
                                Text("\(c.restartCount) restarts").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 6) {
                                StatusDot(state: c.ready ? "running" : (c.state == "waiting" ? "restarting" : "exited"))
                                Text(c.name)
                            }
                            Text(c.image).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                .truncationMode(.middle).textSelection(.enabled)
                        }
                    }
                }
            }
            if !pod.labels.isEmpty {
                Section("Labels") {
                    ForEach(pod.labels.sorted { $0.key < $1.key }, id: \.key) { k, v in
                        LabeledContent(k) { Text(v).textSelection(.enabled) }.font(.caption)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(maxWidth: Brand.Metrics.detailMaxWidth)
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Deployment

struct DeploymentDetailView: View {
    let deployment: K8sDeployment
    let store: KubernetesStore

    var body: some View {
        let d = deployment
        VStack(spacing: 0) {
            Divider()
            DetailHeader(title: d.name, subtitle: "\(d.namespace) · \(d.readyText) ready") {
                K8sIconTile(symbol: KubernetesTab.deployments.symbol, state: d.isHealthy ? "running" : "restarting", size: 32)
            } actions: {
                if store.busy.contains(d.id) {
                    ProgressView().controlSize(.small).frame(width: 24, height: 20)
                } else {
                    Button { store.restart(d) } label: { Label("Restart", systemImage: "arrow.clockwise") }
                        .help("Restart all pods, one at a time (kubectl rollout restart)")
                    Button { store.scaling = d } label: { Label("Scale", systemImage: "plusminus") }
                        .help("Change the number of replicas")
                    Button { store.ask(.deleteDeployment(d)) } label: { Label("Delete", systemImage: "trash") }
                        .help("Delete the deployment and its pods")
                }
            }
            Divider()
            Form {
                Section {
                    CardGrid {
                        StatCard(symbol: "checkmark.circle", title: "Ready", value: d.readyText, detail: "replicas")
                        StatCard(symbol: "arrow.triangle.2.circlepath", title: "Up to Date", value: "\(d.updatedReplicas)")
                        StatCard(symbol: "bolt.horizontal", title: "Available", value: "\(d.availableReplicas)")
                        StatCard(symbol: "clock", title: "Age", value: K8sFormat.age(d.createdAt),
                                 detail: K8sFormat.date(d.createdAt))
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
                Section("General") {
                    LabeledContent("Namespace", value: d.namespace)
                    LabeledContent("Selector") {
                        Text(K8sFormat.labels(d.selector).nilIfEmpty ?? "—").textSelection(.enabled)
                    }
                    ForEach(Array(d.images.enumerated()), id: \.offset) { i, image in
                        LabeledContent(i == 0 ? "Image" : "") {
                            Text(image).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                        }
                    }
                }
                Section("Pods") {
                    let pods = store.pods(of: d)
                    if pods.isEmpty {
                        Text("No pods").foregroundStyle(.secondary)
                    } else {
                        ForEach(pods) { PodLine(pod: $0) }
                    }
                }
            }
            .formStyle(.grouped)
            .frame(maxWidth: Brand.Metrics.detailMaxWidth)
            .frame(maxWidth: .infinity)
        }
    }
}

// MARK: - Service

struct ServiceDetailView: View {
    let service: K8sService
    let store: KubernetesStore

    var body: some View {
        let s = service
        let pods = store.pods(of: s)
        VStack(spacing: 0) {
            Divider()
            DetailHeader(title: s.name, subtitle: "\(s.namespace) · \(s.type)") {
                RoundedRectangle(cornerRadius: 32 * 0.28, style: .continuous)
                    .fill(Brand.iconTile).frame(width: 32, height: 32)
                    .overlay {
                        Image(systemName: KubernetesTab.services.symbol)
                            .font(.system(size: 15, weight: .semibold)).foregroundStyle(Brand.icon)
                    }
            } actions: {
                if store.busy.contains(s.id) {
                    ProgressView().controlSize(.small).frame(width: 24, height: 20)
                } else {
                    Button { store.ask(.deleteService(s)) } label: { Label("Delete", systemImage: "trash") }
                        .help("Delete the service")
                }
            }
            Divider()
            Form {
                Section {
                    CardGrid {
                        StatCard(symbol: "point.3.connected.trianglepath.dotted", title: "Type", value: s.type)
                        StatCard(symbol: "number", title: "Cluster IP", value: s.clusterIP ?? "None",
                                 detail: s.clusterIP == nil ? "headless" : nil)
                        StatCard(symbol: "powerplug", title: "Ports", value: "\(s.ports.count)")
                        StatCard(symbol: "cube", title: "Pods", value: s.selector.isEmpty ? nil : "\(pods.count)",
                                 detail: s.selector.isEmpty ? "no selector" : "\(pods.filter { $0.health == .running }.count) running")
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
                Section("General") {
                    LabeledContent("Namespace", value: s.namespace)
                    LabeledContent("DNS Name") {
                        let dns = "\(s.name).\(s.namespace).svc.cluster.local"
                        HStack(spacing: 4) {
                            Text(dns).font(Brand.Typography.code).lineLimit(1).truncationMode(.middle)
                                .textSelection(.enabled)
                            CopyButton(value: dns, help: "Copy DNS name")
                        }
                    }
                    if !s.externalAddresses.isEmpty {
                        LabeledContent("External") {
                            Text(s.externalAddresses.joined(separator: ", ")).font(Brand.Typography.code)
                                .textSelection(.enabled)
                        }
                    }
                    LabeledContent("Selector") {
                        Text(K8sFormat.labels(s.selector).nilIfEmpty ?? "—").textSelection(.enabled)
                    }
                }
                if !s.ports.isEmpty {
                    Section("Ports") {
                        ForEach(s.ports, id: \.self) { p in
                            LabeledContent {
                                HStack(spacing: 8) {
                                    if let t = p.targetPort { Text("→ \(t)").foregroundStyle(.secondary) }
                                    if let node = p.nodePort {
                                        Button("Open localhost:\(node)") { Browser.open(port: node) }
                                            .buttonStyle(.borderless)
                                            .foregroundStyle(.tint)
                                            .help("Node ports are forwarded to your Mac by Colima")
                                    }
                                }
                            } label: {
                                Text(p.name.map { "\($0)  \(p.text)" } ?? p.text).font(Brand.Typography.code)
                            }
                        }
                    }
                }
                if !s.selector.isEmpty {
                    Section("Pods") {
                        if pods.isEmpty {
                            Text("No pods match the selector").foregroundStyle(.secondary)
                        } else {
                            ForEach(pods) { PodLine(pod: $0) }
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .frame(maxWidth: Brand.Metrics.detailMaxWidth)
            .frame(maxWidth: .infinity)
        }
    }
}

// MARK: - Overview

/// Shown when nothing is selected: counts for the namespaces the filter shows.
struct KubernetesOverview: View {
    let store: KubernetesStore

    var body: some View {
        let counts = store.podCounts
        let deployments = store.visibleDeployments
        ScrollView {
            VStack(alignment: .leading, spacing: Brand.Metrics.sheetSpacing) {
                Text(store.namespace.map { "Namespace \($0)" } ?? "Cluster \(store.kube.context)")
                    .font(.title3.weight(.semibold))
                CardGrid {
                    StatCard(symbol: "play.circle", title: "Running", value: "\(counts[.running, default: 0])",
                             detail: "pods")
                    StatCard(symbol: "hourglass", title: "Pending", value: "\(counts[.pending, default: 0])",
                             detail: "pods")
                    StatCard(symbol: "exclamationmark.triangle", title: "Failing", value: "\(counts[.failed, default: 0])",
                             detail: "pods")
                    StatCard(symbol: "checkmark.circle", title: "Completed", value: "\(counts[.succeeded, default: 0])",
                             detail: "pods")
                    StatCard(symbol: KubernetesTab.deployments.symbol, title: "Deployments",
                             value: "\(deployments.filter(\.isHealthy).count)/\(deployments.count)", detail: "ready")
                    StatCard(symbol: KubernetesTab.services.symbol, title: "Services",
                             value: "\(store.visibleServices.count)")
                    StatCard(symbol: "square.grid.2x2", title: "Namespaces", value: "\(store.namespaces.count)")
                }
                Text("Select a \(String(store.tab.rawValue.dropLast())) to see its details.")
                    .font(.callout).foregroundStyle(.tertiary)
            }
            .padding(Brand.Metrics.sheetPadding)
            .frame(maxWidth: Brand.Metrics.detailMaxWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }
}

// MARK: - Scale sheet

struct ScaleDeploymentSheet: View {
    let deployment: K8sDeployment
    let apply: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var replicas: Int

    init(deployment: K8sDeployment, apply: @escaping (Int) -> Void) {
        self.deployment = deployment
        self.apply = apply
        _replicas = State(initialValue: deployment.replicas)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Brand.Metrics.sheetSpacing) {
            SheetHeader(title: "Scale \(deployment.name)",
                        subtitle: "Set how many pods this deployment runs. 0 stops all of them.",
                        systemImage: "plusminus")
            Stepper(value: $replicas, in: 0...50) {
                HStack {
                    Text("Replicas").font(Brand.Typography.fieldLabel)
                    Spacer()
                    Text("\(replicas)").font(.title3.monospacedDigit().weight(.semibold))
                }
            }
            Text("Currently \(deployment.readyText) ready.").font(Brand.Typography.fieldNote).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                    .modifier(SecondarySheetButton())
                Button("Scale") { apply(replicas); dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(replicas == deployment.replicas)
            }
        }
        .padding(Brand.Metrics.sheetPadding)
        .frame(width: Brand.Metrics.sheetWidth)
    }
}
