import Foundation
import Testing
@testable import CoveKit

/// Names of everything the integration tests create start with this prefix.
let testPrefix = "cove-test-"

struct TimeoutError: Error, CustomStringConvertible {
    let label: String
    let seconds: Double
    var description: String { "Timed out after \(seconds)s: \(label)" }
}

/// One-shot resume guard so a continuation resumes exactly once.
private final class Once<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var cont: CheckedContinuation<T, Error>?
    init(_ c: CheckedContinuation<T, Error>) { cont = c }
    func resume(_ r: Result<T, Error>) {
        lock.lock(); let c = cont; cont = nil; lock.unlock()
        c?.resume(with: r)
    }
}

/// Runs `op` and fails with `TimeoutError` if it does not finish in time.
/// Unlike a task group, a non-cooperative hanging `op` cannot block the return.
func withDeadline<T: Sendable>(_ seconds: Double, _ label: String,
                               _ op: @escaping @Sendable () async throws -> T) async throws -> T {
    try await withCheckedThrowingContinuation { (c: CheckedContinuation<T, Error>) in
        let once = Once(c)
        let work = Task {
            do { once.resume(.success(try await op())) } catch { once.resume(.failure(error)) }
        }
        Task {
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            once.resume(.failure(TimeoutError(label: label, seconds: seconds)))
            work.cancel()
        }
    }
}

struct StreamEnded: Error, CustomStringConvertible {
    let label: String
    let items: Int
    var description: String { "Stream ended early (\(items) items): \(label)" }
}

/// Drains a finite stream. Returns all items; throws what the stream throws or a timeout.
func drain<E: Sendable>(_ stream: AsyncThrowingStream<E, Error>, timeout: Double, label: String) async throws -> [E] {
    try await withDeadline(timeout, label) {
        var items: [E] = []
        for try await e in stream { items.append(e) }
        return items
    }
}

struct DockerCLIError: Error, CustomStringConvertible {
    let args: [String]; let status: Int32; let output: String
    var description: String { "docker \(args.joined(separator: " ")) exited \(status): \(output)" }
}

/// Out-of-band access to the same daemon through the docker CLI (the protocol has no create).
enum DockerCLI {
    static let binary = "/usr/local/bin/docker"

    @discardableResult
    static func run(_ args: [String], allowFailure: Bool = false) throws -> String {
        guard let sock = IntegrationEnv.dockerSocket else { throw DockerCLIError(args: args, status: -1, output: "no socket") }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: binary)
        p.arguments = ["--host", "unix://\(sock)"] + args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        try p.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        let out = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        if p.terminationStatus != 0 && !allowFailure { throw DockerCLIError(args: args, status: p.terminationStatus, output: out) }
        return out
    }

    static let loopScript = "i=0; while true; do echo out-$i; echo err-$i >&2; i=$((i+1)); sleep 0.2; done"

    /// Starts a chatty container (`--init` so SIGTERM stops it fast). Returns the full container id.
    static func runLooper(name: String, tty: Bool = false, labels: [String: String] = [:]) throws -> String {
        var args = ["run", tty ? "-dt" : "-d", "--init", "--name", name]
        for (k, v) in labels.sorted(by: { $0.key < $1.key }) { args += ["--label", "\(k)=\(v)"] }
        args += ["busybox:latest", "sh", "-c", loopScript]
        return try run(args)
    }

    /// Removes every container, volume and network whose name starts with `cove-test-`. Nothing else.
    static func cleanup() {
        let containers = ((try? run(["ps", "-a", "--format", "{{.ID}} {{.Names}}"], allowFailure: true)) ?? "")
            .split(separator: "\n").compactMap { line -> String? in
                let parts = line.split(separator: " ", maxSplits: 1).map(String.init)
                return parts.count == 2 && parts[1].hasPrefix(testPrefix) ? parts[0] : nil
            }
        if !containers.isEmpty { _ = try? run(["rm", "-f"] + containers, allowFailure: true) }
        for kind in ["volume", "network"] {
            let names = ((try? run([kind, "ls", "--format", "{{.Name}}"], allowFailure: true)) ?? "")
                .split(separator: "\n").map(String.init).filter { $0.hasPrefix(testPrefix) }
            if !names.isEmpty { _ = try? run([kind, "rm"] + names, allowFailure: true) }
        }
    }
}

func uniqueName(_ tag: String) -> String { "\(testPrefix)\(tag)-\(UUID().uuidString.prefix(6).lowercased())" }

/// Polls `check` until true or timeout.
func waitUntil(_ seconds: Double, _ label: String, _ check: @escaping @Sendable () async throws -> Bool) async throws {
    let deadline = Date().addingTimeInterval(seconds)
    while Date() < deadline {
        if try await check() { return }
        try await Task.sleep(nanoseconds: 200_000_000)
    }
    throw TimeoutError(label: label, seconds: seconds)
}
