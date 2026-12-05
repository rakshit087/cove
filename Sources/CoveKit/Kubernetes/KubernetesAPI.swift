import Foundation

public enum KubernetesError: Error, Equatable, Sendable, LocalizedError {
    case kubectlNotFound
    case commandFailed(command: String, exitCode: Int32, stderr: String)
    case decoding(String)

    public var errorDescription: String? {
        switch self {
        case .kubectlNotFound: return "The kubectl command was not found. Install it with: brew install kubectl"
        case .commandFailed(let cmd, let code, let stderr): return "\(cmd) failed (exit \(code)): \(stderr)"
        case .decoding(let msg): return "Could not read kubectl output: \(msg)"
        }
    }
}

/// The Kubernetes surface Cove uses, for one cluster (kubectl context). `KubectlClient` shells
/// out to kubectl; `MockKubernetes` is an in-memory fake for previews and tests.
///
/// `namespace` nil means all namespaces.
public protocol KubernetesAPI: AnyObject, Sendable {
    /// The kubectl context this client talks to.
    var context: String { get }
    /// True when kubectl is installed. Without it nothing else works.
    func isInstalled() -> Bool
    /// True when the API server answers its readiness check.
    func isReachable() async -> Bool

    func namespaces() async throws -> [K8sNamespace]
    func pods(namespace: String?) async throws -> [K8sPod]
    func deployments(namespace: String?) async throws -> [K8sDeployment]
    func services(namespace: String?) async throws -> [K8sService]

    func deletePod(namespace: String, name: String) async throws
    /// `kubectl rollout restart`: replaces the pods one by one with the same spec.
    func restartDeployment(namespace: String, name: String) async throws
    func scaleDeployment(namespace: String, name: String, replicas: Int) async throws
    func deleteDeployment(namespace: String, name: String) async throws
    func deleteService(namespace: String, name: String) async throws

    /// Streams log lines of one container. `container` nil picks the pod's only (or default) container.
    func podLogs(namespace: String, name: String, container: String?, tail: Int, follow: Bool)
        -> AsyncThrowingStream<String, Error>
}

/// The kubectl context Colima creates for a profile: `colima` for "default", else `colima-<profile>`.
public func colimaKubeContext(profile: String) -> String {
    profile == "default" ? "colima" : "colima-\(profile)"
}
