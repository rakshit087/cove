import Foundation

/// Docker Engine API client over a Unix domain socket (e.g. ~/.colima/default/docker.sock).
/// STUB: implemented by the Docker client work item.
public final class DockerClient: DockerAPI, @unchecked Sendable {
    public let socketPath: String

    public init(socketPath: String) {
        self.socketPath = socketPath
    }

    public func ping() async throws -> Bool { throw DockerError.notImplemented("ping") }
    public func listContainers(all: Bool) async throws -> [ContainerSummary] { throw DockerError.notImplemented("listContainers") }
    public func inspectContainer(id: String) async throws -> ContainerDetail { throw DockerError.notImplemented("inspectContainer") }
    public func startContainer(id: String) async throws { throw DockerError.notImplemented("startContainer") }
    public func stopContainer(id: String) async throws { throw DockerError.notImplemented("stopContainer") }
    public func restartContainer(id: String) async throws { throw DockerError.notImplemented("restartContainer") }
    public func removeContainer(id: String, force: Bool) async throws { throw DockerError.notImplemented("removeContainer") }
    public func logs(id: String, tail: Int, follow: Bool) -> AsyncThrowingStream<LogLine, Error> {
        AsyncThrowingStream { $0.finish(throwing: DockerError.notImplemented("logs")) }
    }
    public func listImages() async throws -> [ImageSummary] { throw DockerError.notImplemented("listImages") }
    public func removeImage(id: String, force: Bool) async throws { throw DockerError.notImplemented("removeImage") }
    public func pullImage(reference: String) -> AsyncThrowingStream<PullProgress, Error> {
        AsyncThrowingStream { $0.finish(throwing: DockerError.notImplemented("pullImage")) }
    }
    public func listVolumes() async throws -> [DockerVolume] { throw DockerError.notImplemented("listVolumes") }
    public func createVolume(name: String) async throws -> DockerVolume { throw DockerError.notImplemented("createVolume") }
    public func removeVolume(name: String, force: Bool) async throws { throw DockerError.notImplemented("removeVolume") }
    public func listNetworks() async throws -> [DockerNetwork] { throw DockerError.notImplemented("listNetworks") }
    public func createNetwork(name: String) async throws { throw DockerError.notImplemented("createNetwork") }
    public func removeNetwork(id: String) async throws { throw DockerError.notImplemented("removeNetwork") }
    public func events() -> AsyncThrowingStream<DockerEvent, Error> {
        AsyncThrowingStream { $0.finish(throwing: DockerError.notImplemented("events")) }
    }
}
