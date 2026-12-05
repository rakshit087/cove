import Foundation

/// In-memory `DockerAPI` for SwiftUI previews and unit tests. Thread-safe via a lock.
public final class MockDocker: DockerAPI, @unchecked Sendable {
    private let lock = NSLock()
    public private(set) var containers: [ContainerSummary]
    public private(set) var images: [ImageSummary]
    public private(set) var volumes: [DockerVolume]
    public private(set) var networks: [DockerNetwork]
    /// Every mutating call is recorded, e.g. "stop:abc123".
    public private(set) var calls: [String] = []
    public var logLines: [LogLine]

    public init(containers: [ContainerSummary] = MockDocker.sampleContainers,
                images: [ImageSummary] = MockDocker.sampleImages,
                volumes: [DockerVolume] = MockDocker.sampleVolumes,
                networks: [DockerNetwork] = MockDocker.sampleNetworks,
                logLines: [LogLine] = MockDocker.sampleLogs) {
        self.containers = containers; self.images = images; self.volumes = volumes
        self.networks = networks; self.logLines = logLines
    }

    private func record(_ call: String) { lock.lock(); calls.append(call); lock.unlock() }
    private func mutateContainer(_ id: String, _ body: (inout ContainerSummary) -> Void) {
        lock.lock(); defer { lock.unlock() }
        if let i = containers.firstIndex(where: { $0.id == id }) { body(&containers[i]) }
    }

    public func ping() async throws -> Bool { true }

    public func listContainers(all: Bool) async throws -> [ContainerSummary] {
        lock.lock(); defer { lock.unlock() }
        return all ? containers : containers.filter(\.isRunning)
    }

    /// Steady made-up numbers for running containers, derived from the id so they differ per row.
    public func stats(id: String) async throws -> ContainerStats {
        lock.lock(); let c = containers.first { $0.id == id }; lock.unlock()
        guard let c else { throw DockerError.http(status: 404, message: "No such container: \(id)") }
        guard c.isRunning else { throw DockerError.http(status: 409, message: "Container \(id) is not running") }
        let seed = UInt64(abs(id.hashValue % 1000))
        return ContainerStats(
            cpuStats: .init(total: 2_000_000_000 + seed * 3_000_000, system: 100_000_000_000, onlineCPUs: 4),
            precpuStats: .init(total: 2_000_000_000, system: 99_000_000_000, onlineCPUs: 4),
            memoryStats: .init(usage: (40 + seed % 200) << 20, limit: 8 << 30, stats: ["inactive_file": 4 << 20]),
            networks: ["eth0": .init(rxBytes: (seed + 1) * 120_000, txBytes: (seed + 1) * 45_000)])
    }

    public func containerSize(id: String) async throws -> ContainerSize {
        lock.lock(); let c = containers.first { $0.id == id }; lock.unlock()
        guard c != nil else { throw DockerError.http(status: 404, message: "No such container: \(id)") }
        let seed = Int64(abs(id.hashValue % 100))
        return ContainerSize(sizeRw: (2 + seed) << 20, sizeRootFs: (80 + seed) << 20)
    }

    public func inspectContainer(id: String) async throws -> ContainerDetail {
        lock.lock(); let c = containers.first { $0.id == id }; lock.unlock()
        guard let c else { throw DockerError.http(status: 404, message: "No such container: \(id)") }
        return ContainerDetail(
            id: c.id, name: "/" + c.displayName, created: "2026-12-01T10:00:00Z",
            config: .init(image: c.image, env: ["PATH=/usr/local/bin:/usr/bin", "APP_ENV=dev"], cmd: c.command.map { [$0] },
                          entrypoint: nil, workingDir: "/app", tty: false, labels: c.labels),
            state: .init(status: c.state, running: c.isRunning, exitCode: 0, startedAt: "2026-12-03T09:00:00Z", finishedAt: nil),
            mounts: [.init(type: "volume", source: "pgdata", destination: "/var/lib/postgresql/data", rw: true)],
            networkSettings: .init(networks: ["bridge": .init(ipAddress: "172.17.0.2", gateway: "172.17.0.1", macAddress: nil)]))
    }

    public func startContainer(id: String) async throws {
        record("start:\(id)"); mutateContainer(id) { $0.state = "running"; $0.status = "Up 1 second" }
    }
    public func stopContainer(id: String) async throws {
        record("stop:\(id)"); mutateContainer(id) { $0.state = "exited"; $0.status = "Exited (0) 1 second ago" }
    }
    public func restartContainer(id: String) async throws {
        record("restart:\(id)"); mutateContainer(id) { $0.state = "running"; $0.status = "Up 1 second" }
    }
    public func removeContainer(id: String, force: Bool) async throws {
        record("remove:\(id)"); lock.lock(); containers.removeAll { $0.id == id }; lock.unlock()
    }

    public func logs(id: String, tail: Int, follow: Bool) -> AsyncThrowingStream<LogLine, Error> {
        let lines = logLines
        return AsyncThrowingStream { c in
            for l in lines.suffix(tail > 0 ? tail : lines.count) { c.yield(l) }
            c.finish()
        }
    }

    public func listImages() async throws -> [ImageSummary] { lock.lock(); defer { lock.unlock() }; return images }
    public func removeImage(id: String, force: Bool) async throws {
        record("removeImage:\(id)"); lock.lock(); images.removeAll { $0.id == id }; lock.unlock()
    }
    public func pullImage(reference: String) -> AsyncThrowingStream<PullProgress, Error> {
        record("pull:\(reference)")
        return AsyncThrowingStream { c in
            c.yield(.init(status: "Pulling from library/\(reference)"))
            c.yield(.init(status: "Download complete", id: "a1b2c3"))
            c.yield(.init(status: "Status: Downloaded newer image for \(reference)"))
            c.finish()
        }
    }

    public func listVolumes() async throws -> [DockerVolume] { lock.lock(); defer { lock.unlock() }; return volumes }
    public func createVolume(name: String) async throws -> DockerVolume {
        record("createVolume:\(name)")
        let v = DockerVolume(name: name, mountpoint: "/var/lib/docker/volumes/\(name)/_data")
        lock.lock(); volumes.append(v); lock.unlock()
        return v
    }
    public func removeVolume(name: String, force: Bool) async throws {
        record("removeVolume:\(name)"); lock.lock(); volumes.removeAll { $0.name == name }; lock.unlock()
    }

    public func listNetworks() async throws -> [DockerNetwork] { lock.lock(); defer { lock.unlock() }; return networks }
    public func createNetwork(name: String) async throws {
        record("createNetwork:\(name)")
        lock.lock(); networks.append(DockerNetwork(id: UUID().uuidString, name: name)); lock.unlock()
    }
    public func removeNetwork(id: String) async throws {
        record("removeNetwork:\(id)"); lock.lock(); networks.removeAll { $0.id == id }; lock.unlock()
    }

    public func events() -> AsyncThrowingStream<DockerEvent, Error> {
        AsyncThrowingStream { _ in } // never yields; stays open like a real idle stream
    }
}

extension MockDocker {
    public static let sampleContainers: [ContainerSummary] = [
        .init(id: "a1f3c9e2b7d40000", names: ["/web-frontend-1"], image: "node:22-alpine", command: "npm run dev",
              created: 1764750000, state: "running", status: "Up 2 hours",
              ports: [.init(ip: "0.0.0.0", privatePort: 5173, publicPort: 5173)],
              labels: ["com.docker.compose.project": "web", "com.docker.compose.service": "frontend"]),
        .init(id: "b2e4d0f3c8e50000", names: ["/web-db-1"], image: "postgres:17", command: "docker-entrypoint.sh postgres",
              created: 1764750000, state: "running", status: "Up 2 hours",
              ports: [.init(ip: "127.0.0.1", privatePort: 5432, publicPort: 5432)],
              labels: ["com.docker.compose.project": "web", "com.docker.compose.service": "db"]),
        .init(id: "c3f5e1a4d9f60000", names: ["/redis"], image: "redis:7", command: "redis-server",
              created: 1764700000, state: "exited", status: "Exited (0) 3 hours ago"),
        .init(id: "d4a6f2b5e0a70000", names: ["/nginx"], image: "nginx:latest", command: "nginx -g 'daemon off;'",
              created: 1764600000, state: "running", status: "Up 5 minutes",
              ports: [.init(ip: "0.0.0.0", privatePort: 80, publicPort: 8080)]),
    ]
    public static let sampleImages: [ImageSummary] = [
        .init(id: "sha256:1111aaaa2222bbbb", repoTags: ["node:22-alpine"], created: 1764000000, size: 161_000_000, containers: 1),
        .init(id: "sha256:3333cccc4444dddd", repoTags: ["postgres:17"], created: 1763000000, size: 438_000_000, containers: 1),
        .init(id: "sha256:5555eeee6666ffff", repoTags: ["redis:7"], created: 1762000000, size: 117_000_000, containers: 1),
        .init(id: "sha256:7777aaaa8888bbbb", repoTags: ["<none>:<none>"], created: 1761000000, size: 52_000_000, containers: 0),
    ]
    public static let sampleVolumes: [DockerVolume] = [
        .init(name: "pgdata", mountpoint: "/var/lib/docker/volumes/pgdata/_data", createdAt: "2026-11-28T10:00:00Z",
              labels: ["com.docker.compose.project": "web"]),
        .init(name: "cache", mountpoint: "/var/lib/docker/volumes/cache/_data", createdAt: "2026-11-20T10:00:00Z"),
    ]
    public static let sampleNetworks: [DockerNetwork] = [
        .init(id: "n1bridge", name: "bridge", ipam: .init(config: [.init(subnet: "172.17.0.0/16", gateway: "172.17.0.1")])),
        .init(id: "n2host", name: "host", driver: "host"),
        .init(id: "n3none", name: "none", driver: "null"),
        .init(id: "n4web", name: "web_default", ipam: .init(config: [.init(subnet: "172.18.0.0/16", gateway: "172.18.0.1")])),
    ]
    public static let sampleLogs: [LogLine] = [
        .init(stream: .stdout, text: "> web@0.1.0 dev"),
        .init(stream: .stdout, text: "VITE v6.0.0  ready in 312 ms"),
        .init(stream: .stdout, text: "➜  Local:   http://localhost:5173/"),
        .init(stream: .stderr, text: "warn: browserslist data is 7 months old"),
        .init(stream: .stdout, text: #"{"level":"info","msg":"request","path":"/","status":200}"#),
    ]
}
