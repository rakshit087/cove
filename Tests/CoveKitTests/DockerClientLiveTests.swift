import Foundation
import Testing
@testable import CoveKit

/// Read-only checks against a real daemon. Enable with COVE_DOCKER_SOCKET=/path/to/docker.sock.
@Suite struct DockerClientLiveTests {
    static let socket = ProcessInfo.processInfo.environment["COVE_DOCKER_SOCKET"]

    @Test(.enabled(if: socket != nil))
    func pingAndLists() async throws {
        let c = DockerClient(socketPath: Self.socket!)
        #expect(try await c.ping())
        let containers = try await c.listContainers(all: true)
        print("live: \(containers.count) containers")
        _ = try await c.listImages()
        _ = try await c.listVolumes()
        let nets = try await c.listNetworks()
        #expect(nets.contains { $0.name == "bridge" })
        if let first = containers.first {
            let detail = try await c.inspectContainer(id: first.id)
            #expect(detail.id == first.id)
        }
    }

    @Test(.enabled(if: socket != nil))
    func logsOfExistingContainer() async throws {
        let c = DockerClient(socketPath: Self.socket!)
        guard let target = try await c.listContainers(all: true).first else { return }
        var n = 0
        for try await _ in c.logs(id: target.id, tail: 20, follow: false) { n += 1 }
        print("live: \(n) log lines from \(target.displayName)")
    }

    @Test(.enabled(if: socket != nil))
    func eventsStreamCancels() async throws {
        let c = DockerClient(socketPath: Self.socket!)
        let task = Task { for try await _ in c.events() {} }
        try await Task.sleep(nanoseconds: 300_000_000)
        task.cancel()
        _ = try? await task.value
    }

    @Test(.enabled(if: socket != nil))
    func missingContainerIsHTTP404() async throws {
        let c = DockerClient(socketPath: Self.socket!)
        do {
            _ = try await c.inspectContainer(id: "cove-no-such-container")
            Issue.record("expected error")
        } catch DockerError.http(let status, let message) {
            #expect(status == 404)
            #expect(!message.isEmpty)
        }
    }

    /// Pulling a nonexistent image creates nothing and must end the stream with an error.
    @Test(.enabled(if: socket != nil))
    func pullNonexistentImageFails() async throws {
        let c = DockerClient(socketPath: Self.socket!)
        do {
            for try await _ in c.pullImage(reference: "cove-no-such-registry-xyz.invalid/none:zz") {}
            Issue.record("expected error")
        } catch is DockerError {
        }
    }

    @Test func imageReferenceSplitting() {
        #expect(DockerClient.splitImageReference("nginx").tag == "latest")
        #expect(DockerClient.splitImageReference("nginx:1.25") == (image: "nginx", tag: "1.25"))
        #expect(DockerClient.splitImageReference("localhost:5000/foo/bar") == (image: "localhost:5000/foo/bar", tag: "latest"))
        #expect(DockerClient.splitImageReference("localhost:5000/foo:v1") == (image: "localhost:5000/foo", tag: "v1"))
        #expect(DockerClient.splitImageReference("nginx@sha256:abc") == (image: "nginx@sha256:abc", tag: nil))
    }

    @Test func missingSocketIsUnavailable() async throws {
        let path = "/tmp/cove-nonexistent-\(UUID().uuidString).sock"
        let c = DockerClient(socketPath: path)
        #expect(try await c.ping() == false)
        do {
            _ = try await c.listContainers(all: true)
            Issue.record("expected error")
        } catch DockerError.socketUnavailable(let p) {
            #expect(p == path)
        }
    }
}
