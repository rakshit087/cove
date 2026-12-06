import Foundation

/// In-memory `ColimaControlling` for previews and unit tests.
public final class MockColima: ColimaControlling, @unchecked Sendable {
    private let lock = NSLock()
    public private(set) var profiles: [ColimaProfile]
    public private(set) var calls: [String] = []
    public var installed: Bool
    /// Profiles whose k3s cluster is running.
    public private(set) var kubernetesProfiles: Set<String>
    /// Saved settings per profile, as `colima.yaml` would hold them. `start` updates them like
    /// Colima does: runtime, arch, VM type and mount type stick to their first value.
    public private(set) var configs: [String: ColimaConfig] = [:]

    public init(profiles: [ColimaProfile] = MockColima.sampleProfiles, installed: Bool = true,
                kubernetesProfiles: Set<String> = []) {
        self.profiles = profiles; self.installed = installed; self.kubernetesProfiles = kubernetesProfiles
        for p in profiles {
            configs[p.name] = ColimaConfig(cpus: p.cpus, memoryGiB: p.memory.map { Double($0 >> 30) },
                                           diskGiB: p.disk.map { Int($0 >> 30) }, arch: p.arch, runtime: p.runtime,
                                           vmType: "vz", mountType: "virtiofs",
                                           kubernetes: kubernetesProfiles.contains(p.name), rosetta: false,
                                           networkAddress: p.address != nil)
        }
    }

    public func config(profile: String) async throws -> ColimaConfig? {
        lock.withLock { configs[profile] }
    }

    /// Applies start options to the saved config and the listed profile, as `colima start` would.
    private func apply(_ o: ColimaStartOptions, to name: String) {
        lock.lock(); defer { lock.unlock() }
        let isNew = configs[name] == nil
        var c = configs[name] ?? ColimaConfig(cpus: 2, memoryGiB: 2, diskGiB: 100, arch: "aarch64", runtime: "docker",
                                              vmType: "vz", mountType: "virtiofs", kubernetes: false, rosetta: false,
                                              networkAddress: false)
        if let v = o.cpus { c.cpus = v }
        if let v = o.memoryGiB { c.memoryGiB = Double(v) }
        if let v = o.diskGiB, v >= (c.diskGiB ?? 0) { c.diskGiB = v }
        if isNew {
            if let v = o.arch { c.arch = v }
            if let v = o.runtime { c.runtime = v }
            if let v = o.vmType { c.vmType = v }
            if let v = o.mountType { c.mountType = v }
        }
        if let v = o.kubernetes { c.kubernetes = v; if v { kubernetesProfiles.insert(name) } else { kubernetesProfiles.remove(name) } }
        if let v = o.rosetta { c.rosetta = v }
        if let v = o.networkAddress, v { c.networkAddress = true }
        configs[name] = c
        let entry = ColimaProfile(name: name, status: "Stopped", arch: c.arch, cpus: c.cpus,
                                  memory: c.memoryGiB.map { Int64($0) << 30 }, disk: c.diskGiB.map { Int64($0) << 30 },
                                  address: c.networkAddress == true ? "192.168.106.3" : nil, runtime: c.runtime)
        if let i = profiles.firstIndex(where: { $0.name == name }) {
            var p = entry; p.status = profiles[i].status; p.address = profiles[i].address ?? entry.address
            profiles[i] = p
        } else {
            profiles.append(entry)
        }
    }

    private func record(_ c: String) { lock.lock(); calls.append(c); lock.unlock() }
    private func setStatus(_ name: String, _ status: String) {
        lock.lock(); defer { lock.unlock() }
        if let i = profiles.firstIndex(where: { $0.name == name }) { profiles[i].status = status }
        else { profiles.append(ColimaProfile(name: name, status: status, arch: "aarch64", cpus: 4,
                                             memory: 8 << 30, disk: 100 << 30, runtime: "docker")) }
    }

    public func binaryPath() -> String? { installed ? "/opt/homebrew/bin/colima" : nil }

    public func listProfiles() async throws -> [ColimaProfile] {
        guard installed else { throw ColimaError.binaryNotFound }
        lock.lock(); defer { lock.unlock() }; return profiles
    }

    public func status(profile: String) async throws -> ColimaStatus {
        lock.lock(); let p = profiles.first { $0.name == profile }; let k8s = kubernetesProfiles.contains(profile); lock.unlock()
        guard let p, p.isRunning else { throw ColimaError.notRunning(profile: profile) }
        return ColimaStatus(displayName: p.name, driver: "macOS Virtualization.Framework", arch: p.arch, runtime: p.runtime,
                            mountType: "virtiofs", ipAddress: p.address, dockerSocket: "unix://" + dockerSocketPath(profile: profile),
                            kubernetes: k8s, cpu: p.cpus, memory: p.memory, disk: p.disk)
    }

    public func start(profile: String, options: ColimaStartOptions) -> AsyncThrowingStream<String, Error> {
        // Like Colima, which lowercases profile names: `colima start Dev` makes "dev".
        let profile = profile.lowercased()
        record("start:\(profile)")
        apply(options, to: profile)
        return AsyncThrowingStream { c in
            Task {
                for line in ["INFO[0000] starting colima", "INFO[0000] runtime: docker",
                             "INFO[0001] creating and starting ...", "INFO[0004] provisioning ...",
                             "INFO[0005] starting ...", "INFO[0006] done"] {
                    c.yield(line)
                    try? await Task.sleep(nanoseconds: 150_000_000)
                }
                self.setStatus(profile, "Running")
                c.finish()
            }
        }
    }

    public func stop(profile: String, force: Bool) async throws { record("stop:\(profile):\(force)"); setStatus(profile, "Stopped") }
    public func restart(profile: String) async throws { record("restart:\(profile)"); setStatus(profile, "Running") }
    public func delete(profile: String, data: Bool) async throws {
        record("delete:\(profile)" + (data ? ":data" : "")); lock.lock(); profiles.removeAll { $0.name == profile }; configs[profile] = nil; lock.unlock()
    }
    public func startKubernetes(profile: String) -> AsyncThrowingStream<String, Error> {
        record("kubernetes-start:\(profile)")
        return AsyncThrowingStream { c in
            Task {
                for line in ["INFO[0000] installing k3s", "INFO[0002] loading oci images ...",
                             "INFO[0004] starting k3s ...", "INFO[0006] updating config ...", "INFO[0007] done"] {
                    c.yield(line)
                    try? await Task.sleep(nanoseconds: 150_000_000)
                }
                self.lock.withLock { _ = self.kubernetesProfiles.insert(profile) }
                c.finish()
            }
        }
    }

    public func stopKubernetes(profile: String) async throws {
        record("kubernetes-stop:\(profile)")
        lock.withLock { _ = kubernetesProfiles.remove(profile) }
    }

    public func dockerSocketPath(profile: String) -> String { NSHomeDirectory() + "/.colima/\(profile)/docker.sock" }
}

extension MockColima {
    public static let sampleProfiles: [ColimaProfile] = [
        .init(name: "default", status: "Running", arch: "aarch64", cpus: 4, memory: 8 << 30, disk: 100 << 30,
              address: "192.168.106.2", runtime: "docker"),
        .init(name: "work", status: "Stopped", arch: "aarch64", cpus: 2, memory: 4 << 30, disk: 60 << 30, runtime: "docker"),
    ]
}
