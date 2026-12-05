import Foundation

/// A Kubernetes namespace (`kubectl get namespaces`).
public struct K8sNamespace: Hashable, Identifiable, Sendable {
    public var name: String
    /// "Active" or "Terminating".
    public var phase: String
    public var createdAt: Date?

    public var id: String { name }

    public init(name: String, phase: String = "Active", createdAt: Date? = nil) {
        self.name = name; self.phase = phase; self.createdAt = createdAt
    }
}

/// One container inside a pod, with its runtime status.
public struct K8sContainer: Hashable, Sendable {
    public var name: String
    public var image: String
    public var ready: Bool
    public var restartCount: Int
    /// "running", "waiting" or "terminated"; nil before the kubelet reports it.
    public var state: String?
    /// Reason for a waiting or terminated state, e.g. "CrashLoopBackOff", "Completed".
    public var reason: String?

    public init(name: String, image: String, ready: Bool = false, restartCount: Int = 0,
                state: String? = nil, reason: String? = nil) {
        self.name = name; self.image = image; self.ready = ready
        self.restartCount = restartCount; self.state = state; self.reason = reason
    }
}

/// A pod (`kubectl get pods`).
public struct K8sPod: Hashable, Identifiable, Sendable {
    public var name: String
    public var namespace: String
    /// Pod phase: Pending, Running, Succeeded, Failed, Unknown.
    public var phase: String
    public var podIP: String?
    public var node: String?
    public var createdAt: Date?
    /// Set while the pod is being deleted.
    public var deletingSince: Date?
    /// Kind of the controller that owns the pod ("ReplicaSet", "StatefulSet", "Job", …), nil for a bare pod.
    public var ownerKind: String?
    public var ownerName: String?
    public var labels: [String: String]
    public var containers: [K8sContainer]

    public var id: String { "\(namespace)/\(name)" }

    public init(name: String, namespace: String, phase: String, podIP: String? = nil, node: String? = nil,
                createdAt: Date? = nil, deletingSince: Date? = nil, ownerKind: String? = nil,
                ownerName: String? = nil, labels: [String: String] = [:], containers: [K8sContainer] = []) {
        self.name = name; self.namespace = namespace; self.phase = phase; self.podIP = podIP
        self.node = node; self.createdAt = createdAt; self.deletingSince = deletingSince
        self.ownerKind = ownerKind; self.ownerName = ownerName; self.labels = labels
        self.containers = containers
    }

    /// "1/2": ready containers over all containers, as `kubectl get pods` shows it.
    public var readyText: String { "\(containers.filter(\.ready).count)/\(containers.count)" }

    public var restarts: Int { containers.reduce(0) { $0 + $1.restartCount } }

    /// Status text the way `kubectl get pods` shows it: Terminating, a container's waiting or
    /// terminated reason (CrashLoopBackOff, ImagePullBackOff, Error, …), or else the phase.
    public var statusText: String {
        if deletingSince != nil { return "Terminating" }
        if let r = containers.first(where: { $0.state == "waiting" && $0.reason != nil })?.reason { return r }
        if phase != "Succeeded",
           let r = containers.first(where: { $0.state == "terminated" && $0.reason != nil })?.reason { return r }
        return phase
    }

    /// Coarse health bucket for status dots and counts.
    public var health: Health {
        let s = statusText
        if s == "Running" { return containers.allSatisfy(\.ready) ? .running : .pending }
        if s == "Succeeded" || s == "Completed" { return .succeeded }
        if s == "Pending" || s == "ContainerCreating" || s == "PodInitializing" || s == "Terminating" { return .pending }
        return .failed
    }

    public enum Health: String, Sendable, CaseIterable { case running, pending, succeeded, failed }

    /// A controller recreates the pod after a delete, so "Restart" is a delete.
    public var isManaged: Bool { ownerKind != nil }
}

/// A deployment (`kubectl get deployments`).
public struct K8sDeployment: Hashable, Identifiable, Sendable {
    public var name: String
    public var namespace: String
    /// Desired replicas (spec).
    public var replicas: Int
    public var readyReplicas: Int
    public var updatedReplicas: Int
    public var availableReplicas: Int
    public var images: [String]
    public var createdAt: Date?
    /// Labels the deployment selects its pods with.
    public var selector: [String: String]

    public var id: String { "\(namespace)/\(name)" }

    public init(name: String, namespace: String, replicas: Int, readyReplicas: Int = 0, updatedReplicas: Int = 0,
                availableReplicas: Int = 0, images: [String] = [], createdAt: Date? = nil,
                selector: [String: String] = [:]) {
        self.name = name; self.namespace = namespace; self.replicas = replicas
        self.readyReplicas = readyReplicas; self.updatedReplicas = updatedReplicas
        self.availableReplicas = availableReplicas; self.images = images; self.createdAt = createdAt
        self.selector = selector
    }

    /// "2/3", as `kubectl get deployments` shows it.
    public var readyText: String { "\(readyReplicas)/\(replicas)" }
    public var isHealthy: Bool { readyReplicas >= replicas }
}

/// One port of a service.
public struct K8sServicePort: Hashable, Sendable {
    public var name: String?
    public var port: Int
    /// Number or named port of the pods.
    public var targetPort: String?
    public var nodePort: Int?
    public var proto: String

    public init(name: String? = nil, port: Int, targetPort: String? = nil, nodePort: Int? = nil, proto: String = "TCP") {
        self.name = name; self.port = port; self.targetPort = targetPort; self.nodePort = nodePort; self.proto = proto
    }

    /// "80:30080/TCP", as `kubectl get services` shows it.
    public var text: String {
        if let nodePort { return "\(port):\(nodePort)/\(proto)" }
        return "\(port)/\(proto)"
    }
}

/// A service (`kubectl get services`).
public struct K8sService: Hashable, Identifiable, Sendable {
    public var name: String
    public var namespace: String
    /// ClusterIP, NodePort, LoadBalancer or ExternalName.
    public var type: String
    public var clusterIP: String?
    /// External IPs and load balancer ingress addresses.
    public var externalAddresses: [String]
    public var ports: [K8sServicePort]
    public var selector: [String: String]
    public var createdAt: Date?

    public var id: String { "\(namespace)/\(name)" }

    public init(name: String, namespace: String, type: String, clusterIP: String? = nil,
                externalAddresses: [String] = [], ports: [K8sServicePort] = [],
                selector: [String: String] = [:], createdAt: Date? = nil) {
        self.name = name; self.namespace = namespace; self.type = type; self.clusterIP = clusterIP
        self.externalAddresses = externalAddresses; self.ports = ports; self.selector = selector
        self.createdAt = createdAt
    }
}
