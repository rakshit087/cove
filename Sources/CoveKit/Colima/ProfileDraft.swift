import Foundation

/// The settings a profile form edits: what a new profile is created with, or what an existing
/// one should change to. Turns into `colima start` flags.
///
/// Colima keeps a VM's runtime, architecture, VM type and mount type from when it was created
/// (later flags are ignored with a warning), so only `editableFields` can change afterwards.
/// CPUs, memory and disk take effect on the next start; disk can only grow.
public struct ProfileDraft: Hashable, Sendable {
    public var cpus: Int
    public var memoryGiB: Int
    public var diskGiB: Int
    public var runtime: String
    public var arch: String
    public var vmType: String
    public var mountType: String
    public var kubernetes: Bool
    public var rosetta: Bool
    public var networkAddress: Bool

    public init(cpus: Int, memoryGiB: Int, diskGiB: Int, runtime: String, arch: String, vmType: String,
                mountType: String, kubernetes: Bool, rosetta: Bool, networkAddress: Bool) {
        self.cpus = cpus; self.memoryGiB = memoryGiB; self.diskGiB = diskGiB; self.runtime = runtime
        self.arch = arch; self.vmType = vmType; self.mountType = mountType; self.kubernetes = kubernetes
        self.rosetta = rosetta; self.networkAddress = networkAddress
    }

    public static let runtimes = ["docker", "containerd"]
    public static let arches = ["aarch64", "x86_64"]
    public static let vmTypes = ["vz", "qemu"]
    public static let diskStep = 10
    public static let maxDiskGiB = 2000

    /// Mount types each VM type supports: virtiofs needs vz, 9p needs qemu; sshfs works on both.
    public static func mountTypes(for vmType: String) -> [String] {
        vmType == "vz" ? ["virtiofs", "sshfs"] : ["9p", "sshfs"]
    }

    /// The Mac's own architecture, in Colima's naming.
    public static var hostArch: String {
        #if arch(arm64)
        "aarch64"
        #else
        "x86_64"
        #endif
    }

    /// Settings for a new profile: half the Mac's CPUs (2 to 8), a quarter of its memory
    /// (2 to 8 GiB), 100 GiB disk, Docker, the Mac's architecture on Apple's Virtualization
    /// framework with virtiofs mounts.
    public static func defaults(hostCPUs: Int = ProcessInfo.processInfo.activeProcessorCount,
                                hostMemoryGiB: Int = Int(ProcessInfo.processInfo.physicalMemory >> 30),
                                hostArch: String = ProfileDraft.hostArch) -> ProfileDraft {
        var d = ProfileDraft(cpus: min(max(hostCPUs / 2, 2), 8), memoryGiB: min(max(hostMemoryGiB / 4, 2), 8),
                             diskGiB: 100, runtime: "docker", arch: hostArch, vmType: "vz", mountType: "virtiofs",
                             kubernetes: false, rosetta: false, networkAddress: false)
        d.normalize(hostArch: hostArch)
        return d
    }

    /// An existing profile's current settings: its saved config first, then what `colima list`
    /// reports, then Colima's own defaults.
    public init(config: ColimaConfig?, profile: ColimaProfile?) {
        let c = config ?? ColimaConfig()
        cpus = c.cpus ?? profile?.cpus ?? 2
        memoryGiB = c.memoryGiB.map { Int($0.rounded(.up)) } ?? profile?.memory.map { Int(($0 + (1 << 30) - 1) >> 30) } ?? 2
        diskGiB = c.diskGiB ?? profile?.disk.map { Int($0 >> 30) } ?? 100
        runtime = c.runtime ?? profile?.runtime ?? "docker"
        arch = c.arch ?? profile?.arch ?? ProfileDraft.hostArch
        vmType = c.vmType ?? "vz"
        mountType = c.mountType ?? (vmType == "vz" ? "virtiofs" : "sshfs")
        kubernetes = c.kubernetes ?? false
        rosetta = c.rosetta ?? false
        networkAddress = c.networkAddress ?? false
    }

    /// Rosetta runs Intel binaries in an Apple silicon VM: vz only, on an aarch64 VM.
    public func rosettaAvailable(hostArch: String = ProfileDraft.hostArch) -> Bool {
        hostArch == "aarch64" && vmType == "vz" && arch == "aarch64"
    }

    /// Fixes combinations Colima does not run: another architecture than the Mac's needs qemu,
    /// the mount type must suit the VM type, and Rosetta needs vz on aarch64.
    public mutating func normalize(hostArch: String = ProfileDraft.hostArch) {
        if arch != hostArch { vmType = "qemu" }
        if !Self.mountTypes(for: vmType).contains(mountType) { mountType = Self.mountTypes(for: vmType)[0] }
        if !rosettaAvailable(hostArch: hostArch) { rosetta = false }
    }

    /// Every setting, for creating a profile.
    public var createOptions: ColimaStartOptions {
        ColimaStartOptions(cpus: cpus, memoryGiB: memoryGiB, diskGiB: diskGiB, runtime: runtime, vmType: vmType,
                           mountType: mountType, arch: arch, kubernetes: kubernetes,
                           rosetta: rosetta, networkAddress: networkAddress ? true : nil)
    }

    /// Flags for the settings that differ from `original`, limited to what an existing VM can
    /// change. nil when nothing changed. A smaller disk is ignored: disks only grow.
    public func changes(from original: ProfileDraft) -> ColimaStartOptions? {
        var o = ColimaStartOptions()
        var any = false
        if cpus != original.cpus { o.cpus = cpus; any = true }
        if memoryGiB != original.memoryGiB { o.memoryGiB = memoryGiB; any = true }
        if diskGiB > original.diskGiB { o.diskGiB = diskGiB; any = true }
        if kubernetes != original.kubernetes { o.kubernetes = kubernetes; any = true }
        if rosetta != original.rosetta { o.rosetta = rosetta; any = true }
        if networkAddress && !original.networkAddress { o.networkAddress = true; any = true }
        return any ? o : nil
    }
}
