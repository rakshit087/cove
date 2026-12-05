import Foundation

/// Decodes `kubectl get <kind> -o json` output (a `List` with `items`) into Cove's models.
/// Only the fields Cove shows are read; everything else is ignored.
public enum KubernetesParsing {
    static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    static func list<T: Decodable>(_ type: T.Type, _ data: Data) throws -> [T] {
        do {
            return try decoder().decode(RawList<T>.self, from: data).items
        } catch {
            throw KubernetesError.decoding(String(describing: error))
        }
    }

    public static func parseNamespaces(_ data: Data) throws -> [K8sNamespace] {
        try list(RawNamespace.self, data).map {
            K8sNamespace(name: $0.metadata.name, phase: $0.status?.phase ?? "Active",
                         createdAt: $0.metadata.creationTimestamp)
        }
    }

    public static func parsePods(_ data: Data) throws -> [K8sPod] {
        try list(RawPod.self, data).map { raw in
            let statuses = Dictionary((raw.status?.containerStatuses ?? []).map { ($0.name, $0) },
                                      uniquingKeysWith: { a, _ in a })
            let containers = (raw.spec?.containers ?? []).map { c -> K8sContainer in
                let s = statuses[c.name]
                var state: String?, reason: String?
                if let st = s?.state {
                    if st.running != nil { state = "running" }
                    else if let w = st.waiting { state = "waiting"; reason = w.reason }
                    else if let t = st.terminated { state = "terminated"; reason = t.reason }
                }
                return K8sContainer(name: c.name, image: c.image ?? "", ready: s?.ready ?? false,
                                    restartCount: s?.restartCount ?? 0, state: state, reason: reason)
            }
            let owner = raw.metadata.ownerReferences?.first { $0.controller ?? true }
            return K8sPod(name: raw.metadata.name, namespace: raw.metadata.namespace ?? "default",
                          phase: raw.status?.phase ?? "Unknown", podIP: raw.status?.podIP,
                          node: raw.spec?.nodeName, createdAt: raw.metadata.creationTimestamp,
                          deletingSince: raw.metadata.deletionTimestamp, ownerKind: owner?.kind,
                          ownerName: owner?.name, labels: raw.metadata.labels ?? [:], containers: containers)
        }
    }

    public static func parseDeployments(_ data: Data) throws -> [K8sDeployment] {
        try list(RawDeployment.self, data).map { raw in
            K8sDeployment(name: raw.metadata.name, namespace: raw.metadata.namespace ?? "default",
                          // Kubernetes defaults an unset spec.replicas to 1.
                          replicas: raw.spec?.replicas ?? 1,
                          readyReplicas: raw.status?.readyReplicas ?? 0,
                          updatedReplicas: raw.status?.updatedReplicas ?? 0,
                          availableReplicas: raw.status?.availableReplicas ?? 0,
                          images: raw.spec?.template?.spec?.containers.compactMap(\.image) ?? [],
                          createdAt: raw.metadata.creationTimestamp,
                          selector: raw.spec?.selector?.matchLabels ?? [:])
        }
    }

    public static func parseServices(_ data: Data) throws -> [K8sService] {
        try list(RawService.self, data).map { raw in
            let ingress = (raw.status?.loadBalancer?.ingress ?? []).compactMap { $0.ip ?? $0.hostname }
            let external = (raw.spec?.externalIPs ?? []) + ingress
                + (raw.spec?.externalName.map { [$0] } ?? [])
            let ports = (raw.spec?.ports ?? []).map {
                K8sServicePort(name: $0.name, port: $0.port, targetPort: $0.targetPort?.text,
                               nodePort: $0.nodePort, proto: $0.protocol ?? "TCP")
            }
            let clusterIP = raw.spec?.clusterIP
            return K8sService(name: raw.metadata.name, namespace: raw.metadata.namespace ?? "default",
                              type: raw.spec?.type ?? "ClusterIP",
                              clusterIP: clusterIP == "None" || clusterIP?.isEmpty == true ? nil : clusterIP,
                              externalAddresses: external, ports: ports, selector: raw.spec?.selector ?? [:],
                              createdAt: raw.metadata.creationTimestamp)
        }
    }
}

// MARK: Raw kubectl JSON

private struct RawList<T: Decodable>: Decodable { var items: [T] }

private struct RawOwner: Decodable { var kind: String; var name: String; var controller: Bool? }

private struct RawMeta: Decodable {
    var name: String
    var namespace: String?
    var creationTimestamp: Date?
    var deletionTimestamp: Date?
    var labels: [String: String]?
    var ownerReferences: [RawOwner]?
}

private struct RawNamespace: Decodable {
    struct Status: Decodable { var phase: String? }
    var metadata: RawMeta
    var status: Status?
}

private struct RawContainerSpec: Decodable { var name: String; var image: String? }

private struct RawPod: Decodable {
    struct Spec: Decodable { var nodeName: String?; var containers: [RawContainerSpec]? }
    struct Status: Decodable {
        var phase: String?
        var podIP: String?
        var containerStatuses: [ContainerStatus]?
    }
    struct ContainerStatus: Decodable {
        struct Reason: Decodable { var reason: String? }
        struct State: Decodable { var running: Reason?; var waiting: Reason?; var terminated: Reason? }
        var name: String
        var ready: Bool?
        var restartCount: Int?
        var state: State?
    }
    var metadata: RawMeta
    var spec: Spec?
    var status: Status?
}

private struct RawDeployment: Decodable {
    struct Selector: Decodable { var matchLabels: [String: String]? }
    struct PodSpec: Decodable { var containers: [RawContainerSpec] }
    struct Template: Decodable { var spec: PodSpec? }
    struct Spec: Decodable { var replicas: Int?; var selector: Selector?; var template: Template? }
    struct Status: Decodable {
        var readyReplicas: Int?; var updatedReplicas: Int?; var availableReplicas: Int?
    }
    var metadata: RawMeta
    var spec: Spec?
    var status: Status?
}

private struct RawService: Decodable {
    /// `targetPort` is a number or a named port.
    struct IntOrString: Decodable {
        var text: String
        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            if let i = try? c.decode(Int.self) { text = String(i) } else { text = try c.decode(String.self) }
        }
    }
    struct Port: Decodable {
        var name: String?; var port: Int; var targetPort: IntOrString?; var nodePort: Int?; var `protocol`: String?
    }
    struct Spec: Decodable {
        var type: String?; var clusterIP: String?; var externalIPs: [String]?; var externalName: String?
        var ports: [Port]?; var selector: [String: String]?
    }
    struct Ingress: Decodable { var ip: String?; var hostname: String? }
    struct LoadBalancer: Decodable { var ingress: [Ingress]? }
    struct Status: Decodable { var loadBalancer: LoadBalancer? }
    var metadata: RawMeta
    var spec: Spec?
    var status: Status?
}
