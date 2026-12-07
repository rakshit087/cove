import Foundation
import Observation
import CoveKit

/// What the Kubernetes screen can show for the selected profile.
enum KubernetesClusterState: Equatable {
    /// Not checked yet.
    case checking
    /// kubectl is not installed.
    case kubectlMissing
    /// k3s is off for this profile.
    case disabled
    /// `colima kubernetes start` / `stop` is running.
    case enabling, disabling
    /// k3s is on but the API server does not answer yet (it takes a few seconds after start).
    case starting
    case ready
}

/// The three object lists the screen switches between.
enum KubernetesTab: String, CaseIterable, Identifiable {
    case pods, deployments, services
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    /// Singular, lower case: "pod".
    var noun: String { String(rawValue.dropLast()) }
    var symbol: String {
        switch self {
        case .pods: "cube"
        case .deployments: "square.stack.3d.forward.dottedline"
        case .services: "point.3.connected.trianglepath.dotted"
        }
    }
}

/// An action waiting for the user to confirm it.
struct KubernetesConfirmation: Identifiable, Equatable {
    enum Kind: Equatable {
        case enable, disable
        case deletePod(K8sPod), restartPod(K8sPod)
        case deleteDeployment(K8sDeployment)
        case deleteService(K8sService)
    }
    let id = UUID()
    let kind: Kind

    var title: String {
        switch kind {
        case .enable: "Turn on Kubernetes?"
        case .disable: "Turn off Kubernetes?"
        case .deletePod(let p): "Delete pod \u{201C}\(p.name)\u{201D}?"
        case .restartPod(let p): "Restart pod \u{201C}\(p.name)\u{201D}?"
        case .deleteDeployment(let d): "Delete deployment \u{201C}\(d.name)\u{201D}?"
        case .deleteService(let s): "Delete service \u{201C}\(s.name)\u{201D}?"
        }
    }

    var message: String {
        switch kind {
        case .enable:
            "Colima installs and starts k3s inside the running VM. The VM keeps running. The first start downloads k3s and takes a minute or two. Kubernetes stays on until the VM stops."
        case .disable:
            "k3s stops. Your pods stop too, but the cluster's objects are kept and come back when you turn Kubernetes on again."
        case .deletePod(let p):
            p.isManaged
                ? "Its \(p.ownerKind ?? "controller") creates a new pod to replace it."
                : "This pod has no controller, so nothing replaces it. This cannot be undone."
        case .restartPod(let p):
            "Cove deletes the pod and its \(p.ownerKind ?? "controller") starts a new one in its place."
        case .deleteDeployment:
            "The deployment and all its pods are removed. This cannot be undone."
        case .deleteService:
            "The service and its address are removed. Pods are not affected. This cannot be undone."
        }
    }

    var actionTitle: String {
        switch kind {
        case .enable: "Turn On"
        case .disable: "Turn Off"
        case .restartPod: "Restart"
        default: "Delete"
        }
    }

    var isDestructive: Bool {
        switch kind {
        case .enable, .restartPod: false
        default: true
        }
    }
}

/// State of the Kubernetes screen for one profile: whether k3s is on, the namespace filter, and the
/// pod, deployment and service lists. kubectl has no event stream Cove can use cheaply, so `run()`
/// polls while the screen is visible.
@MainActor
@Observable
final class KubernetesStore {
    let colima: any ColimaControlling
    let profile: String
    let kube: any KubernetesAPI

    private(set) var state: KubernetesClusterState = .checking
    private(set) var namespaces: [K8sNamespace] = []
    private(set) var pods: [K8sPod] = []
    private(set) var deployments: [K8sDeployment] = []
    private(set) var services: [K8sService] = []
    private(set) var hasLoaded = false
    /// Last load error, shown in place of the lists until a load succeeds.
    private(set) var loadError: String?
    /// Lines from `colima kubernetes start` while enabling.
    private(set) var enableLog: [String] = []
    /// Object ids (`namespace/name`) with an action in flight.
    private(set) var busy: Set<String> = []

    var tab: KubernetesTab = .pods
    /// nil = all namespaces.
    var namespace: String?
    var query = ""
    /// Hides kube-system and other `kube-*` namespaces when showing all namespaces. Off by default:
    /// a new cluster runs only system pods, and an empty list made it look broken.
    var hideSystem = false
    var selection: String?
    var confirmation: KubernetesConfirmation?
    var errorMessage: String?
    /// Deployment being scaled in the scale sheet.
    var scaling: K8sDeployment?

    static let pollInterval: Duration = .seconds(4)
    static let startingPollInterval: Duration = .seconds(2)

    init(colima: any ColimaControlling, profile: String, kube: any KubernetesAPI) {
        self.colima = colima
        self.profile = profile
        self.kube = kube
    }

    // MARK: Filtering

    static func isSystemNamespace(_ ns: String) -> Bool { ns.hasPrefix("kube-") }

    private func visible(_ ns: String, _ name: String) -> Bool {
        if namespace == nil, hideSystem, Self.isSystemNamespace(ns) { return false }
        let q = query.trimmingCharacters(in: .whitespaces)
        return q.isEmpty || name.localizedCaseInsensitiveContains(q) || ns.localizedCaseInsensitiveContains(q)
    }

    var visiblePods: [K8sPod] {
        pods.filter { visible($0.namespace, $0.name) }
            .sorted { ($0.namespace, $0.name) < ($1.namespace, $1.name) }
    }
    var visibleDeployments: [K8sDeployment] {
        deployments.filter { visible($0.namespace, $0.name) }
            .sorted { ($0.namespace, $0.name) < ($1.namespace, $1.name) }
    }
    var visibleServices: [K8sService] {
        services.filter { visible($0.namespace, $0.name) }
            .sorted { ($0.namespace, $0.name) < ($1.namespace, $1.name) }
    }

    /// Pod counts by health, over the pods the filter shows (search ignored).
    var podCounts: [K8sPod.Health: Int] {
        var c: [K8sPod.Health: Int] = [:]
        for p in pods where namespace != nil || !hideSystem || !Self.isSystemNamespace(p.namespace) {
            c[p.health, default: 0] += 1
        }
        return c
    }

    func pod(id: String?) -> K8sPod? { id.flatMap { id in pods.first { $0.id == id } } }
    func deployment(id: String?) -> K8sDeployment? { id.flatMap { id in deployments.first { $0.id == id } } }
    func service(id: String?) -> K8sService? { id.flatMap { id in services.first { $0.id == id } } }

    /// Pods a deployment selects.
    func pods(of d: K8sDeployment) -> [K8sPod] {
        guard !d.selector.isEmpty else { return [] }
        return pods.filter { p in p.namespace == d.namespace && d.selector.allSatisfy { p.labels[$0.key] == $0.value } }
    }

    /// Pods a service routes to.
    func pods(of s: K8sService) -> [K8sPod] {
        guard !s.selector.isEmpty else { return [] }
        return pods.filter { p in p.namespace == s.namespace && s.selector.allSatisfy { p.labels[$0.key] == $0.value } }
    }

    // MARK: Loading

    /// Works out whether k3s is on, then loads the lists when it is.
    func refresh() async {
        guard state != .enabling, state != .disabling else { return }
        guard kube.isInstalled() else { state = .kubectlMissing; return }
        let enabled: Bool
        do {
            enabled = try await colima.status(profile: profile).kubernetes ?? false
        } catch {
            // VM going away or a transient CLI failure: keep what we have.
            if state == .checking { state = .disabled }
            return
        }
        guard state != .enabling, state != .disabling else { return }
        guard enabled else {
            state = .disabled
            clear()
            return
        }
        guard await kube.isReachable() else {
            state = .starting
            return
        }
        state = .ready
        await loadLists()
    }

    func loadLists() async {
        let kube = kube
        do {
            async let ns = kube.namespaces()
            async let p = kube.pods(namespace: nil)
            async let d = kube.deployments(namespace: nil)
            async let s = kube.services(namespace: nil)
            (namespaces, pods, deployments, services) = try await (ns, p, d, s)
            hasLoaded = true
            loadError = nil
            if let n = namespace, !namespaces.contains(where: { $0.name == n }) { namespace = nil }
            dropStaleSelection()
        } catch is CancellationError {
        } catch {
            loadError = error.localizedDescription
            hasLoaded = true
        }
    }

    private func dropStaleSelection() {
        guard let s = selection else { return }
        let exists: Bool = switch tab {
        case .pods: pod(id: s) != nil
        case .deployments: deployment(id: s) != nil
        case .services: service(id: s) != nil
        }
        if !exists { selection = nil }
    }

    private func clear() {
        namespaces = []; pods = []; deployments = []; services = []
        hasLoaded = false; loadError = nil; selection = nil
    }

    /// Polls until cancelled; faster while the API server is coming up.
    func run() async {
        while !Task.isCancelled {
            await refresh()
            try? await Task.sleep(for: state == .starting ? Self.startingPollInterval : Self.pollInterval)
        }
    }

    // MARK: Turning Kubernetes on and off

    func enable() {
        guard state == .disabled else { return }
        state = .enabling
        enableLog = []
        Task {
            do {
                for try await line in colima.startKubernetes(profile: profile) {
                    enableLog.append(line)
                }
            } catch {
                errorMessage = error.localizedDescription
            }
            state = .checking
            await refresh()
        }
    }

    func disable() {
        guard state == .ready || state == .starting else { return }
        state = .disabling
        Task {
            do {
                try await colima.stopKubernetes(profile: profile)
            } catch {
                errorMessage = error.localizedDescription
            }
            state = .checking
            await refresh()
        }
    }

    // MARK: Object actions

    /// Runs the confirmed action.
    func confirm(_ c: KubernetesConfirmation) {
        confirmation = nil
        switch c.kind {
        case .enable: enable()
        case .disable: disable()
        case .deletePod(let p), .restartPod(let p):
            perform(p.id) { try await $0.deletePod(namespace: p.namespace, name: p.name) }
        case .deleteDeployment(let d):
            perform(d.id) { try await $0.deleteDeployment(namespace: d.namespace, name: d.name) }
        case .deleteService(let s):
            perform(s.id) { try await $0.deleteService(namespace: s.namespace, name: s.name) }
        }
    }

    func ask(_ kind: KubernetesConfirmation.Kind) { confirmation = KubernetesConfirmation(kind: kind) }

    func restart(_ d: K8sDeployment) {
        perform(d.id) { try await $0.restartDeployment(namespace: d.namespace, name: d.name) }
    }

    func scale(_ d: K8sDeployment, to replicas: Int) {
        perform(d.id) { try await $0.scaleDeployment(namespace: d.namespace, name: d.name, replicas: replicas) }
    }

    private func perform(_ id: String, _ action: @escaping @Sendable (any KubernetesAPI) async throws -> Void) {
        guard !busy.contains(id) else { return }
        busy.insert(id)
        let kube = kube
        Task {
            do { try await action(kube) } catch { errorMessage = error.localizedDescription }
            busy.remove(id)
            await loadLists()
        }
    }
}
