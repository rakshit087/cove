import Foundation

/// `KubernetesAPI` over the `kubectl` command-line tool. Every call passes `--context`, so the
/// user's current kubectl context is never used or changed.
public final class KubectlClient: KubernetesAPI, @unchecked Sendable {
    public let context: String
    /// Override for tests (e.g. a fake kubectl shell script). nil = auto-detect.
    public let explicitBinaryPath: String?
    public let discoveryCandidates: [String]
    /// Value of the `PATH` env var used as a last-resort search; nil = process PATH.
    public let discoveryPATH: String?

    public static let defaultCandidates: [String] = [
        "/opt/homebrew/bin/kubectl",
        "/usr/local/bin/kubectl",
        NSHomeDirectory() + "/.local/bin/kubectl",
        "/run/current-system/sw/bin/kubectl",
    ]

    enum Timeout {
        static let probe: TimeInterval = 5
        static let query: TimeInterval = 20
        static let change: TimeInterval = 60
    }

    public init(context: String, binaryPath: String? = nil,
                discoveryCandidates: [String] = KubectlClient.defaultCandidates,
                discoveryPATH: String? = nil) {
        self.context = context
        self.explicitBinaryPath = binaryPath
        self.discoveryCandidates = discoveryCandidates
        self.discoveryPATH = discoveryPATH
    }

    /// Client for the cluster of a Colima profile.
    public convenience init(colimaProfile profile: String) {
        self.init(context: colimaKubeContext(profile: profile))
    }

    // MARK: Running kubectl

    public func binaryPath() -> String? {
        if let explicit = explicitBinaryPath {
            return FileManager.default.isExecutableFile(atPath: explicit) ? explicit : nil
        }
        return ColimaCLI.discover(candidates: discoveryCandidates, path: discoveryPATH, name: "kubectl")
    }

    public func isInstalled() -> Bool { binaryPath() != nil }

    func environment() -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = ColimaCLI.childPATH + (env["PATH"].map { ":" + $0 } ?? "")
        return env
    }

    /// argv (without the binary): `--context <ctx>` followed by `args`.
    func arguments(_ args: [String]) -> [String] { ["--context", context] + args }

    /// `-n <ns>` or `-A` for all namespaces.
    static func scope(_ namespace: String?) -> [String] {
        if let namespace { return ["-n", namespace] }
        return ["-A"]
    }

    static func commandString(_ args: [String]) -> String { (["kubectl"] + args).joined(separator: " ") }

    @discardableResult
    func run(_ args: [String], timeout: TimeInterval) async throws -> ProcessResult {
        guard let bin = binaryPath() else { throw KubernetesError.kubectlNotFound }
        let argv = arguments(args)
        let r = try await ProcessRunner.run(executable: bin, arguments: argv, environment: environment(),
                                            timeout: timeout)
        guard r.exitCode == 0 else {
            throw KubernetesError.commandFailed(command: Self.commandString(argv), exitCode: r.exitCode,
                                                stderr: ColimaCLI.lastLines(r.stderr))
        }
        return r
    }

    func getJSON(_ kind: String, namespace: String?) async throws -> Data {
        Data(try await run(["get", kind] + Self.scope(namespace) + ["-o", "json"], timeout: Timeout.query).stdout.utf8)
    }

    // MARK: KubernetesAPI

    public func isReachable() async -> Bool {
        guard let r = try? await run(["get", "--raw", "/readyz"], timeout: Timeout.probe) else { return false }
        return r.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "ok"
    }

    public func namespaces() async throws -> [K8sNamespace] {
        let r = try await run(["get", "namespaces", "-o", "json"], timeout: Timeout.query)
        return try KubernetesParsing.parseNamespaces(Data(r.stdout.utf8))
    }

    public func pods(namespace: String?) async throws -> [K8sPod] {
        try KubernetesParsing.parsePods(try await getJSON("pods", namespace: namespace))
    }

    public func deployments(namespace: String?) async throws -> [K8sDeployment] {
        try KubernetesParsing.parseDeployments(try await getJSON("deployments", namespace: namespace))
    }

    public func services(namespace: String?) async throws -> [K8sService] {
        try KubernetesParsing.parseServices(try await getJSON("services", namespace: namespace))
    }

    /// Does not wait for the pod to finish terminating.
    public func deletePod(namespace: String, name: String) async throws {
        try await run(["delete", "pod", name, "-n", namespace, "--wait=false"], timeout: Timeout.change)
    }

    public func restartDeployment(namespace: String, name: String) async throws {
        try await run(["rollout", "restart", "deployment/\(name)", "-n", namespace], timeout: Timeout.change)
    }

    public func scaleDeployment(namespace: String, name: String, replicas: Int) async throws {
        try await run(["scale", "deployment/\(name)", "--replicas=\(max(0, replicas))", "-n", namespace],
                      timeout: Timeout.change)
    }

    public func deleteDeployment(namespace: String, name: String) async throws {
        try await run(["delete", "deployment", name, "-n", namespace, "--wait=false"], timeout: Timeout.change)
    }

    public func deleteService(namespace: String, name: String) async throws {
        try await run(["delete", "service", name, "-n", namespace, "--wait=false"], timeout: Timeout.change)
    }

    /// argv (without `--context`) for `kubectl logs`.
    static func logArguments(namespace: String, name: String, container: String?, tail: Int, follow: Bool) -> [String] {
        var a = ["logs", name, "-n", namespace, "--tail=\(tail)"]
        if let container { a += ["-c", container] }
        if follow { a.append("-f") }
        return a
    }

    public func podLogs(namespace: String, name: String, container: String?, tail: Int, follow: Bool)
        -> AsyncThrowingStream<String, Error> {
        guard let bin = binaryPath() else {
            return AsyncThrowingStream { $0.finish(throwing: KubernetesError.kubectlNotFound) }
        }
        let argv = arguments(Self.logArguments(namespace: namespace, name: name, container: container,
                                               tail: tail, follow: follow))
        let command = Self.commandString(argv)
        return ProcessRunner.stream(executable: bin, arguments: argv, environment: environment()) { code, tail in
            KubernetesError.commandFailed(command: command, exitCode: code, stderr: tail)
        }
    }
}
