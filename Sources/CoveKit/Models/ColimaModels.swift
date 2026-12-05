import Foundation

/// One entry of `colima list --json` (NDJSON: one object per line).
/// All fields are optional upstream (`omitempty`), except `name`.
public struct ColimaProfile: Codable, Hashable, Identifiable, Sendable {
    public var name: String
    public var status: String?
    public var arch: String?
    public var cpus: Int?
    /// Bytes.
    public var memory: Int64?
    /// Bytes.
    public var disk: Int64?
    public var address: String?
    public var runtime: String?

    public var id: String { name }

    /// Name to show in the UI. Colima's "default" profile shows as "Default"; other names stay as typed.
    /// Display only: commands, socket paths and settings keep the real name.
    public static func displayName(for name: String) -> String { name == "default" ? "Default" : name }
    public var displayName: String { Self.displayName(for: name) }
    public var isRunning: Bool { status?.lowercased() == "running" }

    public init(name: String, status: String? = nil, arch: String? = nil, cpus: Int? = nil,
                memory: Int64? = nil, disk: Int64? = nil, address: String? = nil, runtime: String? = nil) {
        self.name = name; self.status = status; self.arch = arch; self.cpus = cpus
        self.memory = memory; self.disk = disk; self.address = address; self.runtime = runtime
    }
}

/// Output of `colima status <profile> --json`. The command exits non-zero when the VM is not running.
public struct ColimaStatus: Codable, Hashable, Sendable {
    public var displayName: String?
    public var driver: String?
    public var arch: String?
    public var runtime: String?
    public var mountType: String?
    public var ipAddress: String?
    public var dockerSocket: String?
    public var containerdSocket: String?
    public var kubernetes: Bool?
    public var cpu: Int?
    public var memory: Int64?
    public var disk: Int64?

    enum CodingKeys: String, CodingKey {
        case displayName = "display_name", driver, arch, runtime
        case mountType = "mount_type", ipAddress = "ip_address"
        case dockerSocket = "docker_socket", containerdSocket = "containerd_socket"
        case kubernetes, cpu, memory, disk
    }

    public init(displayName: String? = nil, driver: String? = nil, arch: String? = nil, runtime: String? = nil,
                mountType: String? = nil, ipAddress: String? = nil, dockerSocket: String? = nil,
                containerdSocket: String? = nil, kubernetes: Bool? = nil, cpu: Int? = nil,
                memory: Int64? = nil, disk: Int64? = nil) {
        self.displayName = displayName; self.driver = driver; self.arch = arch; self.runtime = runtime
        self.mountType = mountType; self.ipAddress = ipAddress; self.dockerSocket = dockerSocket
        self.containerdSocket = containerdSocket; self.kubernetes = kubernetes
        self.cpu = cpu; self.memory = memory; self.disk = disk
    }
}

/// Options for `colima start`. nil means "use Colima's default / keep current".
public struct ColimaStartOptions: Hashable, Sendable {
    public var cpus: Int?
    public var memoryGiB: Int?
    public var diskGiB: Int?
    public var runtime: String?      // docker | containerd
    public var vmType: String?       // qemu | vz | krunkit
    public var mountType: String?    // sshfs | 9p | virtiofs
    public var arch: String?         // aarch64 | x86_64
    public var kubernetes: Bool?
    public var rosetta: Bool?
    /// Gives the VM an IP address reachable from the Mac (`--network-address`). Colima cannot
    /// turn it off again once a VM has it.
    public var networkAddress: Bool?

    public init(cpus: Int? = nil, memoryGiB: Int? = nil, diskGiB: Int? = nil, runtime: String? = nil,
                vmType: String? = nil, mountType: String? = nil, arch: String? = nil, kubernetes: Bool? = nil,
                rosetta: Bool? = nil, networkAddress: Bool? = nil) {
        self.cpus = cpus; self.memoryGiB = memoryGiB; self.diskGiB = diskGiB; self.runtime = runtime
        self.vmType = vmType; self.mountType = mountType; self.arch = arch; self.kubernetes = kubernetes
        self.rosetta = rosetta; self.networkAddress = networkAddress
    }
}

/// A profile's saved settings, read from `~/.colima/<profile>/colima.yaml`. Colima reads this
/// file on every start, so it holds what the VM gets next time, even while it is stopped.
/// Fields are nil when the file does not set them.
public struct ColimaConfig: Hashable, Sendable {
    public var cpus: Int?
    public var memoryGiB: Double?
    public var diskGiB: Int?
    public var arch: String?
    public var runtime: String?
    public var vmType: String?
    public var mountType: String?
    public var kubernetes: Bool?
    public var rosetta: Bool?
    public var networkAddress: Bool?

    public init(cpus: Int? = nil, memoryGiB: Double? = nil, diskGiB: Int? = nil, arch: String? = nil,
                runtime: String? = nil, vmType: String? = nil, mountType: String? = nil, kubernetes: Bool? = nil,
                rosetta: Bool? = nil, networkAddress: Bool? = nil) {
        self.cpus = cpus; self.memoryGiB = memoryGiB; self.diskGiB = diskGiB; self.arch = arch
        self.runtime = runtime; self.vmType = vmType; self.mountType = mountType; self.kubernetes = kubernetes
        self.rosetta = rosetta; self.networkAddress = networkAddress
    }
}

/// High-level VM state the UI shows (Colima has no event stream; this is derived by polling).
public enum VMState: String, Sendable, Hashable {
    case unknown, stopped, starting, running, stopping, stuck, notInstalled
}
