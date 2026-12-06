import SwiftUI
import CoveKit

extension K8sPod.Health {
    /// `StatusDot` state: filled when running, half when pending, outlined otherwise.
    var dotState: String {
        switch self {
        case .running: "running"
        case .pending: "restarting"
        case .succeeded, .failed: "exited"
        }
    }
}

enum K8sFormat {
    /// "5m", "3h", "2d": the AGE column of kubectl.
    static func age(_ date: Date?, now: Date = .now) -> String {
        guard let date else { return "—" }
        let s = max(0, Int(now.timeIntervalSince(date)))
        if s < 60 { return "\(s)s" }
        if s < 3600 { return "\(s / 60)m" }
        if s < 86_400 { return "\(s / 3600)h" }
        return "\(s / 86_400)d"
    }

    static func date(_ date: Date?) -> String {
        date?.formatted(date: .abbreviated, time: .shortened) ?? "—"
    }

    static func labels(_ l: [String: String]) -> String {
        l.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: ", ")
    }
}

/// Namespace tag shown in rows when all namespaces are listed.
struct NamespaceTag: View {
    let name: String
    var body: some View {
        Text(name)
            .font(.caption2.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6).padding(.vertical, 1)
            .background(Brand.iconTile, in: Capsule())
            .lineLimit(1)
    }
}

struct PodRow: View {
    let pod: K8sPod
    let showNamespace: Bool
    let isBusy: Bool

    var body: some View {
        HStack(spacing: 10) {
            K8sIconTile(symbol: KubernetesTab.pods.symbol, state: pod.health.dotState, size: 28)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(pod.name).lineLimit(1).truncationMode(.middle)
                    if showNamespace { NamespaceTag(name: pod.namespace) }
                }
                HStack(spacing: 4) {
                    Text(pod.statusText)
                        .foregroundStyle(pod.health == .failed ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                    Text("·")
                    Text("\(pod.readyText) ready")
                    if pod.restarts > 0 {
                        Text("·")
                        Text("\(pod.restarts) restart\(pod.restarts == 1 ? "" : "s")")
                    }
                    Text("·")
                    Text(K8sFormat.age(pod.createdAt))
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            Spacer(minLength: 6)
            if isBusy { ProgressView().controlSize(.small) }
        }
        .padding(.vertical, 4)
        .help("\(pod.namespace)/\(pod.name)\n\(pod.statusText)")
    }
}

struct DeploymentRow: View {
    let deployment: K8sDeployment
    let showNamespace: Bool
    let isBusy: Bool

    var body: some View {
        let d = deployment
        HStack(spacing: 10) {
            K8sIconTile(symbol: KubernetesTab.deployments.symbol, state: d.isHealthy ? "running" : "restarting", size: 28)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(d.name).lineLimit(1).truncationMode(.middle)
                    if showNamespace { NamespaceTag(name: d.namespace) }
                }
                HStack(spacing: 4) {
                    Text("\(d.readyText) ready")
                        .foregroundStyle(d.isHealthy ? AnyShapeStyle(.secondary) : AnyShapeStyle(Brand.statusWarning))
                    Text("·")
                    Text(d.images.first ?? "").truncationMode(.middle)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            Spacer(minLength: 6)
            if isBusy { ProgressView().controlSize(.small) }
        }
        .padding(.vertical, 4)
    }
}

struct ServiceRow: View {
    let service: K8sService
    let showNamespace: Bool

    var body: some View {
        let s = service
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 28 * 0.28, style: .continuous)
                .fill(Brand.iconTile)
                .frame(width: 28, height: 28)
                .overlay {
                    Image(systemName: KubernetesTab.services.symbol)
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(Brand.icon)
                }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(s.name).lineLimit(1).truncationMode(.middle)
                    if showNamespace { NamespaceTag(name: s.namespace) }
                }
                HStack(spacing: 4) {
                    Text(s.type)
                    Text("·")
                    Text(s.ports.map(\.text).joined(separator: ", ").nilIfEmpty ?? "No ports")
                        .truncationMode(.tail)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            Spacer(minLength: 6)
        }
        .padding(.vertical, 4)
    }
}

extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

// MARK: - Context menus

struct PodMenu: View {
    let pod: K8sPod
    let store: KubernetesStore

    var body: some View {
        if pod.isManaged {
            Button("Restart…", systemImage: "arrow.clockwise") { store.ask(.restartPod(pod)) }
        }
        Button("Copy Name", systemImage: "doc.on.doc") { Pasteboard.copy(pod.name) }
        Button("Copy kubectl logs Command", systemImage: "terminal") {
            Pasteboard.copy("kubectl --context \(store.kube.context) logs -f \(pod.name) -n \(pod.namespace)")
        }
        Divider()
        Button("Delete…", systemImage: "trash", role: .destructive) { store.ask(.deletePod(pod)) }
    }
}

struct DeploymentMenu: View {
    let deployment: K8sDeployment
    let store: KubernetesStore

    var body: some View {
        Button("Restart", systemImage: "arrow.clockwise") { store.restart(deployment) }
        Button("Scale…", systemImage: "plusminus") { store.scaling = deployment }
        Button("Copy Name", systemImage: "doc.on.doc") { Pasteboard.copy(deployment.name) }
        Divider()
        Button("Delete…", systemImage: "trash", role: .destructive) { store.ask(.deleteDeployment(deployment)) }
    }
}

struct ServiceMenu: View {
    let service: K8sService
    let store: KubernetesStore

    var body: some View {
        Button("Copy Name", systemImage: "doc.on.doc") { Pasteboard.copy(service.name) }
        Button("Copy Cluster DNS Name", systemImage: "network") {
            Pasteboard.copy("\(service.name).\(service.namespace).svc.cluster.local")
        }
        Divider()
        Button("Delete…", systemImage: "trash", role: .destructive) { store.ask(.deleteService(service)) }
    }
}

/// Rounded monochrome tile with a Kubernetes object glyph and, when given, a status dot badge.
struct K8sIconTile: View {
    let symbol: String
    var state: String?
    var size: CGFloat = 28

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
            .fill(Brand.iconTile)
            .frame(width: size, height: size)
            .overlay {
                Image(systemName: symbol).font(.system(size: size * 0.45, weight: .semibold))
                    .foregroundStyle(Brand.icon)
            }
            .overlay(alignment: .bottomTrailing) {
                if let state {
                    StatusDot(state: state, size: size * 0.3)
                        .background(Circle().fill(Color(nsColor: .windowBackgroundColor)).padding(-1.5))
                        .offset(x: 2, y: 2)
                        .accessibilityHidden(true)
                }
            }
    }
}
