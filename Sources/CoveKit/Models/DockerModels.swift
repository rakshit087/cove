import Foundation

// Docker Engine API models. Field names follow the API's PascalCase JSON.
// Only fields the UI needs are decoded; unknown fields are ignored.

public struct PortBinding: Codable, Hashable, Sendable {
    public var ip: String?
    public var privatePort: Int
    public var publicPort: Int?
    public var type: String

    enum CodingKeys: String, CodingKey { case ip = "IP", privatePort = "PrivatePort", publicPort = "PublicPort", type = "Type" }

    public init(ip: String? = nil, privatePort: Int, publicPort: Int? = nil, type: String = "tcp") {
        self.ip = ip; self.privatePort = privatePort; self.publicPort = publicPort; self.type = type
    }
}

/// `GET /containers/json` item.
public struct ContainerSummary: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var names: [String]
    public var image: String
    public var imageID: String?
    public var command: String?
    /// Unix seconds.
    public var created: Int64
    /// created | running | paused | restarting | removing | exited | dead
    public var state: String
    /// Human string, e.g. "Up 2 hours".
    public var status: String
    public var ports: [PortBinding]
    public var labels: [String: String]

    enum CodingKeys: String, CodingKey {
        case id = "Id", names = "Names", image = "Image", imageID = "ImageID", command = "Command"
        case created = "Created", state = "State", status = "Status", ports = "Ports", labels = "Labels"
    }

    public init(id: String, names: [String], image: String, imageID: String? = nil, command: String? = nil,
                created: Int64, state: String, status: String, ports: [PortBinding] = [], labels: [String: String] = [:]) {
        self.id = id; self.names = names; self.image = image; self.imageID = imageID; self.command = command
        self.created = created; self.state = state; self.status = status; self.ports = ports; self.labels = labels
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        names = try c.decodeIfPresent([String].self, forKey: .names) ?? []
        image = try c.decodeIfPresent(String.self, forKey: .image) ?? ""
        imageID = try c.decodeIfPresent(String.self, forKey: .imageID)
        command = try c.decodeIfPresent(String.self, forKey: .command)
        created = try c.decodeIfPresent(Int64.self, forKey: .created) ?? 0
        state = try c.decodeIfPresent(String.self, forKey: .state) ?? "unknown"
        status = try c.decodeIfPresent(String.self, forKey: .status) ?? ""
        ports = try c.decodeIfPresent([PortBinding].self, forKey: .ports) ?? []
        labels = try c.decodeIfPresent([String: String].self, forKey: .labels) ?? [:]
    }

    /// Name without the leading "/".
    public var displayName: String { (names.first ?? String(id.prefix(12))).trimmingCharacters(in: CharacterSet(charactersIn: "/")) }
    public var shortID: String { String(id.prefix(12)) }
    public var isRunning: Bool { state == "running" }
    public var composeProject: String? { labels["com.docker.compose.project"] }
    public var composeService: String? { labels["com.docker.compose.service"] }
    /// Created by the cluster's kubelet (pod sandboxes and pod containers). Kubernetes owns these:
    /// stopping or deleting one only makes it recreate them, so they are managed from the
    /// Kubernetes screen, not as plain containers.
    public var isKubernetesManaged: Bool {
        labels["io.kubernetes.pod.name"] != nil || displayName.hasPrefix("k8s_")
    }
}

/// Subset of `GET /containers/{id}/json`.
public struct ContainerDetail: Codable, Hashable, Sendable {
    public struct Config: Codable, Hashable, Sendable {
        public var image: String?
        public var env: [String]?
        public var cmd: [String]?
        public var entrypoint: [String]?
        public var workingDir: String?
        public var tty: Bool?
        public var labels: [String: String]?
        enum CodingKeys: String, CodingKey {
            case image = "Image", env = "Env", cmd = "Cmd", entrypoint = "Entrypoint"
            case workingDir = "WorkingDir", tty = "Tty", labels = "Labels"
        }
    }
    public struct State: Codable, Hashable, Sendable {
        public var status: String?
        public var running: Bool?
        public var exitCode: Int?
        public var startedAt: String?
        public var finishedAt: String?
        enum CodingKeys: String, CodingKey {
            case status = "Status", running = "Running", exitCode = "ExitCode"
            case startedAt = "StartedAt", finishedAt = "FinishedAt"
        }
    }
    public struct Mount: Codable, Hashable, Sendable {
        public var type: String?
        public var source: String?
        public var destination: String?
        public var rw: Bool?
        enum CodingKeys: String, CodingKey { case type = "Type", source = "Source", destination = "Destination", rw = "RW" }
    }
    public struct NetworkSettings: Codable, Hashable, Sendable {
        public struct Endpoint: Codable, Hashable, Sendable {
            public var ipAddress: String?
            public var gateway: String?
            public var macAddress: String?
            enum CodingKeys: String, CodingKey { case ipAddress = "IPAddress", gateway = "Gateway", macAddress = "MacAddress" }
        }
        public var networks: [String: Endpoint]?
        enum CodingKeys: String, CodingKey { case networks = "Networks" }
    }

    public var id: String
    public var name: String
    public var created: String?
    public var config: Config?
    public var state: State?
    public var mounts: [Mount]?
    public var networkSettings: NetworkSettings?

    enum CodingKeys: String, CodingKey {
        case id = "Id", name = "Name", created = "Created", config = "Config"
        case state = "State", mounts = "Mounts", networkSettings = "NetworkSettings"
    }
}

/// `GET /images/json` item.
public struct ImageSummary: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var repoTags: [String]
    public var created: Int64
    /// Bytes.
    public var size: Int64
    public var containers: Int?

    enum CodingKeys: String, CodingKey { case id = "Id", repoTags = "RepoTags", created = "Created", size = "Size", containers = "Containers" }

    public init(id: String, repoTags: [String], created: Int64, size: Int64, containers: Int? = nil) {
        self.id = id; self.repoTags = repoTags; self.created = created; self.size = size; self.containers = containers
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        repoTags = try c.decodeIfPresent([String].self, forKey: .repoTags) ?? []
        created = try c.decodeIfPresent(Int64.self, forKey: .created) ?? 0
        size = try c.decodeIfPresent(Int64.self, forKey: .size) ?? 0
        containers = try c.decodeIfPresent(Int.self, forKey: .containers)
    }

    /// "sha256:abc..." -> "abc..." (12 chars).
    public var shortID: String { String(id.replacingOccurrences(of: "sha256:", with: "").prefix(12)) }
    public var primaryTag: String { repoTags.first(where: { $0 != "<none>:<none>" }) ?? "<none>" }
}

/// `GET /volumes` item.
public struct DockerVolume: Codable, Hashable, Identifiable, Sendable {
    public var name: String
    public var driver: String
    public var mountpoint: String
    public var createdAt: String?
    public var labels: [String: String]?
    public var scope: String?

    enum CodingKeys: String, CodingKey { case name = "Name", driver = "Driver", mountpoint = "Mountpoint", createdAt = "CreatedAt", labels = "Labels", scope = "Scope" }

    public var id: String { name }

    public init(name: String, driver: String = "local", mountpoint: String = "", createdAt: String? = nil,
                labels: [String: String]? = nil, scope: String? = "local") {
        self.name = name; self.driver = driver; self.mountpoint = mountpoint; self.createdAt = createdAt
        self.labels = labels; self.scope = scope
    }
}

/// `GET /volumes` envelope.
public struct VolumeListResponse: Codable, Sendable {
    public var volumes: [DockerVolume]?
    enum CodingKeys: String, CodingKey { case volumes = "Volumes" }
}

/// `GET /networks` item.
public struct DockerNetwork: Codable, Hashable, Identifiable, Sendable {
    public struct IPAMConfig: Codable, Hashable, Sendable {
        public var subnet: String?
        public var gateway: String?
        enum CodingKeys: String, CodingKey { case subnet = "Subnet", gateway = "Gateway" }
    }
    public struct IPAM: Codable, Hashable, Sendable {
        public var config: [IPAMConfig]?
        enum CodingKeys: String, CodingKey { case config = "Config" }
    }

    public var id: String
    public var name: String
    public var driver: String?
    public var scope: String?
    public var isInternal: Bool?
    public var created: String?
    public var ipam: IPAM?

    enum CodingKeys: String, CodingKey { case id = "Id", name = "Name", driver = "Driver", scope = "Scope", isInternal = "Internal", created = "Created", ipam = "IPAM" }

    public init(id: String, name: String, driver: String? = "bridge", scope: String? = "local",
                isInternal: Bool? = false, created: String? = nil, ipam: IPAM? = nil) {
        self.id = id; self.name = name; self.driver = driver; self.scope = scope
        self.isInternal = isInternal; self.created = created; self.ipam = ipam
    }

    /// Built-in networks that cannot be removed.
    public var isBuiltIn: Bool { ["bridge", "host", "none"].contains(name) }
}

/// One line of container output.
public struct LogLine: Hashable, Sendable {
    public enum Stream: Sendable, Hashable { case stdout, stderr }
    public var stream: Stream
    public var text: String
    public init(stream: Stream, text: String) { self.stream = stream; self.text = text }
}

/// `GET /events` item.
public struct DockerEvent: Codable, Hashable, Sendable {
    public struct Actor: Codable, Hashable, Sendable {
        public var id: String?
        public var attributes: [String: String]?
        enum CodingKeys: String, CodingKey { case id = "ID", attributes = "Attributes" }
    }
    /// container | image | volume | network | ...
    public var type: String
    /// start | die | destroy | pull | ...
    public var action: String
    public var actor: Actor?
    public var time: Int64?

    enum CodingKeys: String, CodingKey { case type = "Type", action = "Action", actor = "Actor", time }

    public init(type: String, action: String, actor: Actor? = nil, time: Int64? = nil) {
        self.type = type; self.action = action; self.actor = actor; self.time = time
    }
}

/// One progress message of `POST /images/create`.
public struct PullProgress: Codable, Hashable, Sendable {
    public var status: String?
    public var id: String?
    public var progress: String?
    public var error: String?
    public init(status: String? = nil, id: String? = nil, progress: String? = nil, error: String? = nil) {
        self.status = status; self.id = id; self.progress = progress; self.error = error
    }
}
