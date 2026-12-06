import Foundation

/// Wraps the `colima` command-line tool.
public final class ColimaCLI: ColimaControlling, @unchecked Sendable {
    /// Override for tests (e.g. a fake colima shell script). nil = auto-detect.
    public let explicitBinaryPath: String?
    /// COLIMA_HOME; defaults to ~/.colima.
    public let colimaHome: String
    /// Places to look when no explicit path is given (GUI apps do not inherit the shell PATH).
    public let discoveryCandidates: [String]
    /// Value of the `PATH` env var used as a last-resort search; nil = process PATH.
    public let discoveryPATH: String?

    public static let defaultCandidates: [String] = [
        "/opt/homebrew/bin/colima",
        "/usr/local/bin/colima",
        NSHomeDirectory() + "/.local/bin/colima",
        "/run/current-system/sw/bin/colima",
    ]

    /// PATH handed to child processes: colima itself calls `limactl` and `docker`.
    public static let childPATH = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"

    enum Timeout {
        static let query: TimeInterval = 15
        static let stop: TimeInterval = 120
        static let long: TimeInterval = 300
    }

    public init(binaryPath: String? = nil, colimaHome: String? = nil,
                discoveryCandidates: [String] = ColimaCLI.defaultCandidates,
                discoveryPATH: String? = nil) {
        self.explicitBinaryPath = binaryPath
        self.colimaHome = colimaHome ?? (NSHomeDirectory() + "/.colima")
        self.discoveryCandidates = discoveryCandidates
        self.discoveryPATH = discoveryPATH
    }

    // MARK: Discovery

    /// First executable among `candidates`, then each `PATH` entry; nil if none.
    static func discover(candidates: [String], path: String?, name: String = "colima") -> String? {
        let fm = FileManager.default
        func ok(_ p: String) -> Bool {
            var isDir: ObjCBool = false
            return fm.fileExists(atPath: p, isDirectory: &isDir) && !isDir.boolValue && fm.isExecutableFile(atPath: p)
        }
        for c in candidates where ok(c) { return c }
        for dir in (path ?? ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":") {
            let p = String(dir) + "/" + name
            if ok(p) { return p }
        }
        return nil
    }

    public func binaryPath() -> String? {
        if let explicit = explicitBinaryPath {
            return FileManager.default.isExecutableFile(atPath: explicit) ? explicit : nil
        }
        return Self.discover(candidates: discoveryCandidates, path: discoveryPATH)
    }

    /// Environment for child processes.
    func childEnvironment() -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        let existing = env["PATH"].map { ":" + $0 } ?? ""
        env["PATH"] = Self.childPATH + existing
        if colimaHome != NSHomeDirectory() + "/.colima" { env["COLIMA_HOME"] = colimaHome }
        return env
    }

    func requireBinary() throws -> String {
        guard let b = binaryPath() else { throw ColimaError.binaryNotFound }
        return b
    }

    static func commandString(_ args: [String]) -> String { (["colima"] + args).joined(separator: " ") }

    /// Runs a colima command to completion; non-zero exit -> commandFailed.
    @discardableResult
    func runChecked(_ args: [String], timeout: TimeInterval) async throws -> ProcessResult {
        let bin = try requireBinary()
        let result = try await ProcessRunner.run(executable: bin, arguments: args,
                                                 environment: childEnvironment(), timeout: timeout)
        guard result.exitCode == 0 else {
            throw ColimaError.commandFailed(command: Self.commandString(args), exitCode: result.exitCode,
                                            stderr: Self.lastLines(result.stderr))
        }
        return result
    }

    static func lastLines(_ s: String, _ n: Int = 20) -> String {
        s.split(whereSeparator: \.isNewline).suffix(n).joined(separator: "\n")
    }

    // MARK: ColimaControlling

    public func listProfiles() async throws -> [ColimaProfile] {
        let r = try await runChecked(["list", "--json"], timeout: Timeout.query)
        return try ColimaParsing.parseProfiles(Data(r.stdout.utf8))
    }
    public func status(profile: String) async throws -> ColimaStatus {
        let bin = try requireBinary()
        let args = ["status", profile, "--json"]
        let r = try await ProcessRunner.run(executable: bin, arguments: args,
                                            environment: childEnvironment(), timeout: Timeout.query)
        // colima exits non-zero when the VM is not running.
        guard r.exitCode == 0 else { throw ColimaError.notRunning(profile: profile) }
        return try ColimaParsing.parseStatus(Data(r.stdout.utf8))
    }
    public func config(profile: String) async throws -> ColimaConfig? {
        let url = URL(fileURLWithPath: "\(colimaHome)/\(profile)/colima.yaml")
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        return ColimaParsing.parseConfig(text)
    }

    /// argv (without the binary) for `colima start`.
    static func startArguments(profile: String, options o: ColimaStartOptions) -> [String] {
        var a = ["start", profile]
        if let v = o.cpus { a += ["--cpus", String(v)] }
        if let v = o.memoryGiB { a += ["--memory", String(v)] }
        if let v = o.diskGiB { a += ["--disk", String(v)] }
        if let v = o.runtime { a += ["--runtime", v] }
        if let v = o.arch { a += ["--arch", v] }
        if let v = o.vmType { a += ["--vm-type", v] }
        if let v = o.mountType { a += ["--mount-type", v] }
        if let v = o.kubernetes { a.append(v ? "--kubernetes" : "--kubernetes=false") }
        if let v = o.rosetta { a.append(v ? "--vz-rosetta" : "--vz-rosetta=false") }
        if let v = o.networkAddress { a.append(v ? "--network-address" : "--network-address=false") }
        return a
    }

    public func start(profile: String, options: ColimaStartOptions) -> AsyncThrowingStream<String, Error> {
        guard let bin = binaryPath() else {
            return AsyncThrowingStream { $0.finish(throwing: ColimaError.binaryNotFound) }
        }
        let args = Self.startArguments(profile: profile, options: options)
        let command = Self.commandString(args)
        return ProcessRunner.stream(executable: bin, arguments: args, environment: childEnvironment()) { code, tail in
            ColimaError.commandFailed(command: command, exitCode: code, stderr: tail)
        }
    }
    public func stop(profile: String, force: Bool) async throws {
        try await runChecked(["stop", profile] + (force ? ["--force"] : []), timeout: Timeout.stop)
    }

    public func restart(profile: String) async throws {
        try await runChecked(["restart", profile], timeout: Timeout.long)
    }

    /// Passes `--data` only when asked: by default the profile's container data is kept.
    public func delete(profile: String, data: Bool) async throws {
        try await runChecked(["delete", profile, "--force"] + (data ? ["--data"] : []), timeout: Timeout.long)
    }
    static func kubernetesArguments(_ action: String, profile: String) -> [String] {
        ["kubernetes", action, "--profile", profile]
    }

    public func startKubernetes(profile: String) -> AsyncThrowingStream<String, Error> {
        guard let bin = binaryPath() else {
            return AsyncThrowingStream { $0.finish(throwing: ColimaError.binaryNotFound) }
        }
        let args = Self.kubernetesArguments("start", profile: profile)
        let command = Self.commandString(args)
        return ProcessRunner.stream(executable: bin, arguments: args, environment: childEnvironment()) { code, tail in
            ColimaError.commandFailed(command: command, exitCode: code, stderr: tail)
        }
    }

    public func stopKubernetes(profile: String) async throws {
        try await runChecked(Self.kubernetesArguments("stop", profile: profile), timeout: Timeout.stop)
    }

    public func dockerSocketPath(profile: String) -> String { "\(colimaHome)/\(profile)/docker.sock" }
}
