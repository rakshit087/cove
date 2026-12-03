import Foundation

/// Wraps the `colima` command-line tool.
/// STUB: implemented by the Colima service work item.
public final class ColimaCLI: ColimaControlling, @unchecked Sendable {
    /// Override for tests (e.g. a fake colima shell script). nil = auto-detect.
    public let explicitBinaryPath: String?
    /// COLIMA_HOME; defaults to ~/.colima.
    public let colimaHome: String

    public init(binaryPath: String? = nil, colimaHome: String? = nil) {
        self.explicitBinaryPath = binaryPath
        self.colimaHome = colimaHome ?? (NSHomeDirectory() + "/.colima")
    }

    public func binaryPath() -> String? { explicitBinaryPath }
    public func listProfiles() async throws -> [ColimaProfile] { throw ColimaError.notImplemented("listProfiles") }
    public func status(profile: String) async throws -> ColimaStatus { throw ColimaError.notImplemented("status") }
    public func start(profile: String, options: ColimaStartOptions) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { $0.finish(throwing: ColimaError.notImplemented("start")) }
    }
    public func stop(profile: String, force: Bool) async throws { throw ColimaError.notImplemented("stop") }
    public func restart(profile: String) async throws { throw ColimaError.notImplemented("restart") }
    public func delete(profile: String) async throws { throw ColimaError.notImplemented("delete") }
    public func dockerSocketPath(profile: String) -> String { "\(colimaHome)/\(profile)/docker.sock" }
}
