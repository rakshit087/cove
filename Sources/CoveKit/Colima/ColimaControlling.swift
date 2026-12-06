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
    /// The profile's saved settings from `colima.yaml`; nil when the profile has no config yet.
    func config(profile: String) async throws -> ColimaConfig?
    /// `colima start <profile> [flags]`. Yields log lines from stderr/stdout as they arrive.
    /// Finishes normally on exit code 0, throws `.commandFailed` otherwise.
    func start(profile: String, options: ColimaStartOptions) -> AsyncThrowingStream<String, Error>
    func stop(profile: String, force: Bool) async throws
    func restart(profile: String) async throws
    /// `colima delete <profile> --force`: removes the VM and its settings. With `data`, also
    /// `--data`, which removes the container runtime data (images, containers, volumes) that
    /// Colima otherwise keeps for a profile created again under the same name.
    func delete(profile: String, data: Bool) async throws
    /// `colima kubernetes start -p <profile>`: provisions and starts k3s inside the running VM,
    /// without restarting it. Yields log lines. Colima does not save this in the profile's config,
    /// so k3s stays off after the next VM start unless it is started with `--kubernetes`.
    func startKubernetes(profile: String) -> AsyncThrowingStream<String, Error>
    /// `colima kubernetes stop -p <profile>`: stops k3s, keeping the cluster's data.
    func stopKubernetes(profile: String) async throws
    /// Expected docker socket path for a profile (`~/.colima/<profile>/docker.sock`), without asking colima.
    func dockerSocketPath(profile: String) -> String
}

extension ColimaControlling {
    /// Deletes the profile's VM, keeping its container data.
    public func delete(profile: String) async throws { try await delete(profile: profile, data: false) }
}
