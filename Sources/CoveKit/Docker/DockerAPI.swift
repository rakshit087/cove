import Foundation

public enum DockerError: Error, Equatable, Sendable, LocalizedError {
    case socketUnavailable(String)
    case http(status: Int, message: String)
    case decoding(String)
    case notImplemented(String)

    public var errorDescription: String? {
        switch self {
        case .socketUnavailable(let path): return "Docker socket not reachable at \(path)"
        case .http(let status, let message): return "Docker API error \(status): \(message)"
        case .decoding(let msg): return "Could not read Docker response: \(msg)"
        case .notImplemented(let what): return "Not implemented: \(what)"
        }
    }
}

/// The Docker Engine API surface Cove uses. `DockerClient` is the real implementation;
/// `MockDocker` is an in-memory fake for previews and tests.
public protocol DockerAPI: AnyObject, Sendable {
    func ping() async throws -> Bool

    // Containers
    func listContainers(all: Bool) async throws -> [ContainerSummary]
    func inspectContainer(id: String) async throws -> ContainerDetail
    /// One stats reading (`stream=false`; the engine waits about a second to fill the CPU delta).
    func stats(id: String) async throws -> ContainerStats
    /// Writable-layer and total size (`inspect ?size=1`; slower than a plain inspect).
    func containerSize(id: String) async throws -> ContainerSize
    func startContainer(id: String) async throws
    func stopContainer(id: String) async throws
    func restartContainer(id: String) async throws
    func removeContainer(id: String, force: Bool) async throws
    /// Streams log lines. Handles the 8-byte multiplexed header for non-TTY containers.
    func logs(id: String, tail: Int, follow: Bool) -> AsyncThrowingStream<LogLine, Error>

    // Images
    func listImages() async throws -> [ImageSummary]
    func removeImage(id: String, force: Bool) async throws
    func pullImage(reference: String) -> AsyncThrowingStream<PullProgress, Error>

    // Volumes
    func listVolumes() async throws -> [DockerVolume]
    func createVolume(name: String) async throws -> DockerVolume
    func removeVolume(name: String, force: Bool) async throws

    // Networks
    func listNetworks() async throws -> [DockerNetwork]
    func createNetwork(name: String) async throws
    func removeNetwork(id: String) async throws

    // Events (long-lived NDJSON stream)
    func events() -> AsyncThrowingStream<DockerEvent, Error>
}
