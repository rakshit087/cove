import Foundation

/// In-memory `ColimaControlling` for previews and unit tests.
public final class MockColima: ColimaControlling, @unchecked Sendable {
    private let lock = NSLock()
    public private(set) var profiles: [ColimaProfile]
    public private(set) var calls: [String] = []
    public var installed: Bool
    /// Profiles whose k3s cluster is running.
    public private(set) var kubernetesProfiles: Set<String>

    public init(profiles: [ColimaProfile] = MockColima.sampleProfiles, installed: Bool = true,
                kubernetesProfiles: Set<String> = []) {
        self.profiles = profiles; self.installed = installed; self.kubernetesProfiles = kubernetesProfiles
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
        record("start:\(profile)")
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
    public func delete(profile: String) async throws {
        record("delete:\(profile)"); lock.lock(); profiles.removeAll { $0.name == profile }; lock.unlock()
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
