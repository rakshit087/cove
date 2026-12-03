import Foundation

public enum ColimaError: Error, Equatable, Sendable, LocalizedError {
    case binaryNotFound
    case commandFailed(command: String, exitCode: Int32, stderr: String)
    case decoding(String)
    case notRunning(profile: String)
    case notImplemented(String)

    public var errorDescription: String? {
        switch self {
        case .binaryNotFound: return "The colima command was not found. Install it with: brew install colima docker"
        case .commandFailed(let cmd, let code, let stderr): return "\(cmd) failed (exit \(code)): \(stderr)"
        case .decoding(let msg): return "Could not read colima output: \(msg)"
        case .notRunning(let profile): return "Profile \(profile) is not running"
        case .notImplemented(let what): return "Not implemented: \(what)"
        }
    }
}

/// Lifecycle control of Colima profiles (VMs). `ColimaCLI` shells out to the `colima` binary;
/// `MockColima` is an in-memory fake.
public protocol ColimaControlling: AnyObject, Sendable {
    /// Absolute path of the colima binary, or nil when not installed.
    func binaryPath() -> String?
    /// `colima list --json` (NDJSON).
    func listProfiles() async throws -> [ColimaProfile]
    /// `colima status <profile> --json`. Throws `.notRunning` when the command exits non-zero.
    func status(profile: String) async throws -> ColimaStatus
    /// `colima start <profile> [flags]`. Yields log lines from stderr/stdout as they arrive.
    /// Finishes normally on exit code 0, throws `.commandFailed` otherwise.
    func start(profile: String, options: ColimaStartOptions) -> AsyncThrowingStream<String, Error>
    func stop(profile: String, force: Bool) async throws
    func restart(profile: String) async throws
    func delete(profile: String) async throws
    /// Expected docker socket path for a profile (`~/.colima/<profile>/docker.sock`), without asking colima.
    func dockerSocketPath(profile: String) -> String
}
