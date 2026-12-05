import Foundation

/// In-memory `KubernetesAPI` for previews and unit tests. Deleting a managed pod brings up a
/// replacement, and scaling or restarting a deployment changes its pods, like a real cluster would.
public final class MockKubernetes: KubernetesAPI, @unchecked Sendable {
    public let context: String
    private let lock = NSLock()
    private var _namespaces: [K8sNamespace]
    private var _pods: [K8sPod]
    private var _deployments: [K8sDeployment]
    private var _services: [K8sService]
    private var _calls: [String] = []
    private var counter = 0
    public var installed: Bool
    public var reachable: Bool
    /// Lines `podLogs` yields.
    public var logLines: [String]

    public init(context: String = "colima", namespaces: [K8sNamespace] = MockKubernetes.sampleNamespaces,
                pods: [K8sPod] = MockKubernetes.samplePods, deployments: [K8sDeployment] = MockKubernetes.sampleDeployments,
                services: [K8sService] = MockKubernetes.sampleServices, installed: Bool = true, reachable: Bool = true,
                logLines: [String] = MockKubernetes.sampleLogLines) {
        self.context = context; self._namespaces = namespaces; self._pods = pods
        self._deployments = deployments; self._services = services
        self.installed = installed; self.reachable = reachable; self.logLines = logLines
    }

    public var calls: [String] { lock.withLock { _calls } }

    private func record(_ c: String) { lock.withLock { _calls.append(c) } }
    private func check() throws { if !installed { throw KubernetesError.kubectlNotFound } }
    private func filter<T>(_ items: [T], _ ns: String?, _ key: (T) -> String) -> [T] {
        guard let ns else { return items }
        return items.filter { key($0) == ns }
    }

    public func isInstalled() -> Bool { installed }
    public func isReachable() async -> Bool { installed && reachable }

    public func namespaces() async throws -> [K8sNamespace] { try check(); return lock.withLock { _namespaces } }
    public func pods(namespace: String?) async throws -> [K8sPod] {
        try check(); return lock.withLock { filter(_pods, namespace, \.namespace) }
    }
    public func deployments(namespace: String?) async throws -> [K8sDeployment] {
        try check(); return lock.withLock { filter(_deployments, namespace, \.namespace) }
    }
    public func services(namespace: String?) async throws -> [K8sService] {
        try check(); return lock.withLock { filter(_services, namespace, \.namespace) }
    }

    public func deletePod(namespace: String, name: String) async throws {
        try check(); record("delete-pod:\(namespace)/\(name)")
        lock.withLock {
            guard let i = _pods.firstIndex(where: { $0.namespace == namespace && $0.name == name }) else { return }
            let old = _pods.remove(at: i)
            // A controller replaces the pod it owns.
            if old.isManaged, old.ownerKind != "Job" { _pods.insert(freshPod(like: old), at: i) }
        }
    }

    public func restartDeployment(namespace: String, name: String) async throws {
        try check(); record("restart-deployment:\(namespace)/\(name)")
        lock.withLock {
            for i in _pods.indices where _pods[i].namespace == namespace && owned(_pods[i], by: name) {
                _pods[i] = freshPod(like: _pods[i])
            }
        }
    }

    public func scaleDeployment(namespace: String, name: String, replicas: Int) async throws {
        try check(); record("scale-deployment:\(namespace)/\(name):\(replicas)")
        lock.withLock {
            guard let d = _deployments.firstIndex(where: { $0.namespace == namespace && $0.name == name }) else { return }
            let n = max(0, replicas)
            _deployments[d].replicas = n
            _deployments[d].readyReplicas = n; _deployments[d].updatedReplicas = n; _deployments[d].availableReplicas = n
            var mine = _pods.filter { $0.namespace == namespace && owned($0, by: name) }
            _pods.removeAll { $0.namespace == namespace && owned($0, by: name) }
            if mine.count > n { mine.removeLast(mine.count - n) }
            let template = mine.first ?? K8sPod(
                name: name, namespace: namespace, phase: "Running", node: "colima", ownerKind: "ReplicaSet",
                ownerName: "\(name)-7d9f8c6b5", labels: _deployments[d].selector,
                containers: _deployments[d].images.enumerated().map {
                    K8sContainer(name: $0.offset == 0 ? name : "sidecar-\($0.offset)", image: $0.element,
                                 ready: true, state: "running")
                })
            while mine.count < n { mine.append(freshPod(like: template)) }
            _pods.append(contentsOf: mine)
        }
    }

    public func deleteDeployment(namespace: String, name: String) async throws {
        try check(); record("delete-deployment:\(namespace)/\(name)")
        lock.withLock {
            _deployments.removeAll { $0.namespace == namespace && $0.name == name }
            _pods.removeAll { $0.namespace == namespace && owned($0, by: name) }
        }
    }

    public func deleteService(namespace: String, name: String) async throws {
        try check(); record("delete-service:\(namespace)/\(name)")
        lock.withLock { _services.removeAll { $0.namespace == namespace && $0.name == name } }
    }

    public func podLogs(namespace: String, name: String, container: String?, tail: Int, follow: Bool)
        -> AsyncThrowingStream<String, Error> {
        record("logs:\(namespace)/\(name):\(container ?? "-")")
        let lines = Array(logLines.suffix(tail))
        let installed = installed
        return AsyncThrowingStream { c in
            let task = Task {
                guard installed else { c.finish(throwing: KubernetesError.kubectlNotFound); return }
                for l in lines { c.yield(l) }
                var n = 0
                while follow, !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    n += 1
                    c.yield("\(ISO8601DateFormatter().string(from: .now)) INFO tick \(n) from \(container ?? name)")
                }
                c.finish()
            }
            c.onTermination = { _ in task.cancel() }
        }
    }

    // MARK: Helpers (call with lock held)

    /// The pod belongs to deployment `name` through its ReplicaSet (`<name>-<hash>`).
    private func owned(_ pod: K8sPod, by deployment: String) -> Bool {
        guard pod.ownerKind == "ReplicaSet", let owner = pod.ownerName else { return false }
        return owner.hasPrefix(deployment + "-")
    }

    private func freshPod(like pod: K8sPod) -> K8sPod {
        counter += 1
        var p = pod
        let base = pod.ownerName ?? pod.name
        p.name = "\(base)-\(String(format: "%05x", (0x1a2b3 &* counter) & 0xfffff))"
        p.phase = "Running"
        p.createdAt = .now
        p.deletingSince = nil
        p.podIP = "10.42.0.\(100 + counter % 150)"
        p.containers = pod.containers.map {
            var c = $0; c.ready = true; c.restartCount = 0; c.state = "running"; c.reason = nil; return c
        }
        return p
    }
}

extension MockKubernetes {
    private static func ago(_ minutes: Double) -> Date { Date(timeIntervalSinceNow: -minutes * 60) }

    public static let sampleNamespaces: [K8sNamespace] = [
        .init(name: "default", createdAt: ago(60 * 24 * 3)),
        .init(name: "kube-system", createdAt: ago(60 * 24 * 3)),
        .init(name: "kube-public", createdAt: ago(60 * 24 * 3)),
        .init(name: "web", createdAt: ago(60 * 5)),
    ]

    public static let samplePods: [K8sPod] = [
        .init(name: "frontend-6c7b9d5f4-x2kqp", namespace: "web", phase: "Running", podIP: "10.42.0.12", node: "colima",
              createdAt: ago(290), ownerKind: "ReplicaSet", ownerName: "frontend-6c7b9d5f4",
              labels: ["app": "frontend"],
              containers: [.init(name: "nginx", image: "nginx:1.27", ready: true, state: "running")]),
        .init(name: "frontend-6c7b9d5f4-m8wzt", namespace: "web", phase: "Running", podIP: "10.42.0.13", node: "colima",
              createdAt: ago(290), ownerKind: "ReplicaSet", ownerName: "frontend-6c7b9d5f4",
              labels: ["app": "frontend"],
              containers: [.init(name: "nginx", image: "nginx:1.27", ready: true, state: "running")]),
        .init(name: "api-5f8d7c9b6-q4rtn", namespace: "web", phase: "Running", podIP: "10.42.0.14", node: "colima",
              createdAt: ago(45), ownerKind: "ReplicaSet", ownerName: "api-5f8d7c9b6", labels: ["app": "api"],
              containers: [.init(name: "api", image: "ghcr.io/acme/api:2.3.1", ready: false, restartCount: 7,
                                 state: "waiting", reason: "CrashLoopBackOff"),
                           .init(name: "envoy", image: "envoyproxy/envoy:v1.31", ready: true, state: "running")]),
        .init(name: "redis-0", namespace: "web", phase: "Running", podIP: "10.42.0.15", node: "colima",
              createdAt: ago(300), ownerKind: "StatefulSet", ownerName: "redis", labels: ["app": "redis"],
              containers: [.init(name: "redis", image: "redis:7-alpine", ready: true, state: "running")]),
        .init(name: "migrate-29811-tx7lk", namespace: "web", phase: "Succeeded", node: "colima",
              createdAt: ago(280), ownerKind: "Job", ownerName: "migrate-29811",
              containers: [.init(name: "migrate", image: "ghcr.io/acme/api:2.3.1", state: "terminated",
                                 reason: "Completed")]),
        .init(name: "worker-7b8c9d6f5-hj2lp", namespace: "web", phase: "Pending", node: nil,
              createdAt: ago(2), ownerKind: "ReplicaSet", ownerName: "worker-7b8c9d6f5", labels: ["app": "worker"],
              containers: [.init(name: "worker", image: "ghcr.io/acme/worker:latest", state: "waiting",
                                 reason: "ImagePullBackOff")]),
        .init(name: "debug", namespace: "default", phase: "Running", podIP: "10.42.0.20", node: "colima",
              createdAt: ago(12),
              containers: [.init(name: "debug", image: "busybox:1.36", ready: true, state: "running")]),
        .init(name: "coredns-ccb96694c-7vn2d", namespace: "kube-system", phase: "Running", podIP: "10.42.0.2",
              node: "colima", createdAt: ago(60 * 24 * 3), ownerKind: "ReplicaSet", ownerName: "coredns-ccb96694c",
              labels: ["k8s-app": "kube-dns"],
              containers: [.init(name: "coredns", image: "rancher/mirrored-coredns-coredns:1.12.0", ready: true,
                                 restartCount: 1, state: "running")]),
        .init(name: "local-path-provisioner-5cf85fd84d-9xk2b", namespace: "kube-system", phase: "Running",
              podIP: "10.42.0.3", node: "colima", createdAt: ago(60 * 24 * 3), ownerKind: "ReplicaSet",
              ownerName: "local-path-provisioner-5cf85fd84d",
              containers: [.init(name: "local-path-provisioner", image: "rancher/local-path-provisioner:v0.0.30",
                                 ready: true, state: "running")]),
        .init(name: "metrics-server-5985cbc9d7-plm4w", namespace: "kube-system", phase: "Running", podIP: "10.42.0.4",
              node: "colima", createdAt: ago(60 * 24 * 3), ownerKind: "ReplicaSet",
              ownerName: "metrics-server-5985cbc9d7",
              containers: [.init(name: "metrics-server", image: "rancher/mirrored-metrics-server:v0.7.2",
                                 ready: true, state: "running")]),
    ]

    public static let sampleDeployments: [K8sDeployment] = [
        .init(name: "frontend", namespace: "web", replicas: 2, readyReplicas: 2, updatedReplicas: 2, availableReplicas: 2,
              images: ["nginx:1.27"], createdAt: ago(290), selector: ["app": "frontend"]),
        .init(name: "api", namespace: "web", replicas: 1, readyReplicas: 0, updatedReplicas: 1, availableReplicas: 0,
              images: ["ghcr.io/acme/api:2.3.1", "envoyproxy/envoy:v1.31"], createdAt: ago(45),
              selector: ["app": "api"]),
        .init(name: "worker", namespace: "web", replicas: 1, readyReplicas: 0, updatedReplicas: 1, availableReplicas: 0,
              images: ["ghcr.io/acme/worker:latest"], createdAt: ago(2), selector: ["app": "worker"]),
        .init(name: "coredns", namespace: "kube-system", replicas: 1, readyReplicas: 1, updatedReplicas: 1,
              availableReplicas: 1, images: ["rancher/mirrored-coredns-coredns:1.12.0"], createdAt: ago(60 * 24 * 3),
              selector: ["k8s-app": "kube-dns"]),
        .init(name: "local-path-provisioner", namespace: "kube-system", replicas: 1, readyReplicas: 1,
              updatedReplicas: 1, availableReplicas: 1, images: ["rancher/local-path-provisioner:v0.0.30"],
              createdAt: ago(60 * 24 * 3)),
        .init(name: "metrics-server", namespace: "kube-system", replicas: 1, readyReplicas: 1, updatedReplicas: 1,
              availableReplicas: 1, images: ["rancher/mirrored-metrics-server:v0.7.2"], createdAt: ago(60 * 24 * 3)),
    ]

    public static let sampleServices: [K8sService] = [
        .init(name: "kubernetes", namespace: "default", type: "ClusterIP", clusterIP: "10.43.0.1",
              ports: [.init(name: "https", port: 443, targetPort: "6443")], createdAt: ago(60 * 24 * 3)),
        .init(name: "frontend", namespace: "web", type: "LoadBalancer", clusterIP: "10.43.12.7",
              externalAddresses: ["192.168.106.2"], ports: [.init(name: "http", port: 80, targetPort: "80", nodePort: 31080)],
              selector: ["app": "frontend"], createdAt: ago(290)),
        .init(name: "api", namespace: "web", type: "NodePort", clusterIP: "10.43.88.20",
              ports: [.init(name: "http", port: 8080, targetPort: "http", nodePort: 30080)], selector: ["app": "api"],
              createdAt: ago(45)),
        .init(name: "redis", namespace: "web", type: "ClusterIP", clusterIP: nil,
              ports: [.init(port: 6379, targetPort: "6379")], selector: ["app": "redis"], createdAt: ago(300)),
        .init(name: "kube-dns", namespace: "kube-system", type: "ClusterIP", clusterIP: "10.43.0.10",
              ports: [.init(name: "dns", port: 53, targetPort: "53", proto: "UDP"),
                      .init(name: "dns-tcp", port: 53, targetPort: "53")],
              selector: ["k8s-app": "kube-dns"], createdAt: ago(60 * 24 * 3)),
    ]

    public static let sampleLogLines: [String] = [
        "2026-12-05T07:40:01Z INFO starting server version=2.3.1",
        "2026-12-05T07:40:01Z INFO loading config from /etc/app/config.yaml",
        "2026-12-05T07:40:02Z INFO connecting to redis at redis.web.svc:6379",
        "2026-12-05T07:40:02Z WARN slow connect to redis (812ms)",
        "2026-12-05T07:40:03Z INFO listening on :8080",
        "2026-12-05T07:40:09Z INFO GET /healthz 200 1ms",
        "2026-12-05T07:40:19Z INFO GET /healthz 200 1ms",
        "2026-12-05T07:40:21Z ERROR GET /api/orders 500 34ms: database not ready",
    ]
}
