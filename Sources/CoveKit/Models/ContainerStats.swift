import Foundation

/// Body of `GET /containers/{id}/stats?stream=false`. Only the fields Cove shows.
public struct ContainerStats: Decodable, Sendable, Equatable {
    public struct CPU: Decodable, Sendable, Equatable {
        public struct Usage: Decodable, Sendable, Equatable {
            public var totalUsage: UInt64?
            enum CodingKeys: String, CodingKey { case totalUsage = "total_usage" }
            public init(totalUsage: UInt64?) { self.totalUsage = totalUsage }
        }
        public var cpuUsage: Usage?
        public var systemCPUUsage: UInt64?
        public var onlineCPUs: Int?
        enum CodingKeys: String, CodingKey {
            case cpuUsage = "cpu_usage", systemCPUUsage = "system_cpu_usage", onlineCPUs = "online_cpus"
        }
        public init(total: UInt64?, system: UInt64?, onlineCPUs: Int?) {
            cpuUsage = Usage(totalUsage: total); systemCPUUsage = system; self.onlineCPUs = onlineCPUs
        }
    }
    public struct Memory: Decodable, Sendable, Equatable {
        public var usage: UInt64?
        public var limit: UInt64?
        public var stats: [String: UInt64]?
        public init(usage: UInt64?, limit: UInt64?, stats: [String: UInt64]? = nil) {
            self.usage = usage; self.limit = limit; self.stats = stats
        }
    }
    public struct Network: Decodable, Sendable, Equatable {
        public var rxBytes: UInt64?
        public var txBytes: UInt64?
        enum CodingKeys: String, CodingKey { case rxBytes = "rx_bytes", txBytes = "tx_bytes" }
        public init(rxBytes: UInt64?, txBytes: UInt64?) { self.rxBytes = rxBytes; self.txBytes = txBytes }
    }

    public var cpuStats: CPU?
    public var precpuStats: CPU?
    public var memoryStats: Memory?
    public var networks: [String: Network]?

    enum CodingKeys: String, CodingKey {
        case cpuStats = "cpu_stats", precpuStats = "precpu_stats", memoryStats = "memory_stats", networks
    }

    public init(cpuStats: CPU?, precpuStats: CPU?, memoryStats: Memory?, networks: [String: Network]?) {
        self.cpuStats = cpuStats; self.precpuStats = precpuStats
        self.memoryStats = memoryStats; self.networks = networks
    }
}

/// Disk use of one container, from `GET /containers/{id}/json?size=1`.
public struct ContainerSize: Decodable, Sendable, Equatable {
    /// Bytes written by the container (its writable layer).
    public var sizeRw: Int64
    /// Total size of all its layers, image included.
    public var sizeRootFs: Int64
    enum CodingKeys: String, CodingKey { case sizeRw = "SizeRw", sizeRootFs = "SizeRootFs" }
    public init(sizeRw: Int64, sizeRootFs: Int64) { self.sizeRw = sizeRw; self.sizeRootFs = sizeRootFs }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sizeRw = try c.decodeIfPresent(Int64.self, forKey: .sizeRw) ?? 0
        sizeRootFs = try c.decodeIfPresent(Int64.self, forKey: .sizeRootFs) ?? 0
    }
}

/// One container's numbers as shown on the stat cards, or several added up.
public struct StatsSample: Sendable, Equatable {
    /// Percent of one CPU, like `docker stats` (200% = two full cores).
    public var cpuPercent: Double
    public var memoryUsed: Int64
    public var memoryLimit: Int64
    public var networkRx: Int64
    public var networkTx: Int64

    public init(cpuPercent: Double, memoryUsed: Int64, memoryLimit: Int64, networkRx: Int64, networkTx: Int64) {
        self.cpuPercent = cpuPercent; self.memoryUsed = memoryUsed; self.memoryLimit = memoryLimit
        self.networkRx = networkRx; self.networkTx = networkTx
    }

    /// Same maths as the docker CLI: CPU from the delta against the previous reading, memory
    /// without the page cache (`inactive_file`, or `cache` on cgroup v1).
    public init(_ s: ContainerStats) {
        let cpu = Double(s.cpuStats?.cpuUsage?.totalUsage ?? 0) - Double(s.precpuStats?.cpuUsage?.totalUsage ?? 0)
        let system = Double(s.cpuStats?.systemCPUUsage ?? 0) - Double(s.precpuStats?.systemCPUUsage ?? 0)
        let cores = Double(s.cpuStats?.onlineCPUs ?? 1)
        cpuPercent = cpu > 0 && system > 0 ? cpu / system * cores * 100 : 0
        let usage = Int64(s.memoryStats?.usage ?? 0)
        let cache = Int64(s.memoryStats?.stats?["inactive_file"] ?? s.memoryStats?.stats?["cache"] ?? 0)
        memoryUsed = max(0, usage - cache)
        memoryLimit = Int64(s.memoryStats?.limit ?? 0)
        networkRx = Int64(s.networks?.values.reduce(0) { $0 + ($1.rxBytes ?? 0) } ?? 0)
        networkTx = Int64(s.networks?.values.reduce(0) { $0 + ($1.txBytes ?? 0) } ?? 0)
    }

    /// Sum for a group: CPU, memory and network add up; the limit is the largest one (containers
    /// share the VM, so adding limits would overstate it). nil when there is nothing to add.
    public static func total(_ samples: [StatsSample]) -> StatsSample? {
        guard !samples.isEmpty else { return nil }
        return StatsSample(cpuPercent: samples.reduce(0) { $0 + $1.cpuPercent },
                           memoryUsed: samples.reduce(0) { $0 + $1.memoryUsed },
                           memoryLimit: samples.map(\.memoryLimit).max() ?? 0,
                           networkRx: samples.reduce(0) { $0 + $1.networkRx },
                           networkTx: samples.reduce(0) { $0 + $1.networkTx })
    }
}
