import Foundation

public struct ProcessResult: Sendable, Equatable {
    public var exitCode: Int32
    public var stdout: String
    public var stderr: String
}

public enum ProcessRunnerError: Error, Equatable, Sendable {
    case launchFailed(String)
    case timedOut(seconds: TimeInterval)
}

/// Splits a byte stream into lines, keeping partial lines between reads.
struct LineBuffer {
    private var pending = Data()

    /// Appends data, returns every completed line (without terminator). Empty lines are dropped.
    mutating func append(_ data: Data) -> [String] {
        pending.append(data)
        var lines: [String] = []
        while let idx = pending.firstIndex(where: { $0 == 0x0A || $0 == 0x0D }) {
            let lineData = pending[pending.startIndex..<idx]
            var next = pending.index(after: idx)
            // swallow \r\n as one terminator
            if pending[idx] == 0x0D, next < pending.endIndex, pending[next] == 0x0A {
                next = pending.index(after: next)
            }
            if !lineData.isEmpty { lines.append(String(decoding: lineData, as: UTF8.self)) }
            pending = Data(pending[next...])
        }
        return lines
    }

    /// Remaining partial line at EOF.
    mutating func flush() -> String? {
        defer { pending = Data() }
        return pending.isEmpty ? nil : String(decoding: pending, as: UTF8.self)
    }
}

/// Thread-safe byte collector.
private final class DataBox: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()
    func append(_ d: Data) { lock.withLock { data.append(d) } }
    var value: Data { lock.withLock { data } }
}

/// Mutable state shared between pipe handlers of one streaming run.
private final class StreamState: @unchecked Sendable {
    let lock = NSLock()
    var buffers = [LineBuffer(), LineBuffer()]
    var tail: [String] = []
    let tailLimit: Int
    init(tailLimit: Int) { self.tailLimit = tailLimit }

    /// Call with lock held.
    func record(stderrLine line: String) {
        tail.append(line)
        if tail.count > tailLimit { tail.removeFirst(tail.count - tailLimit) }
    }
}

/// Async wrapper around `Process`.
public enum ProcessRunner {
    /// Runs to completion. Terminates the child on timeout (throws `.timedOut`) or task cancellation.
    public static func run(
        executable: String,
        arguments: [String],
        environment: [String: String]? = nil,
        timeout: TimeInterval = 60
    ) async throws -> ProcessResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        if let environment { process.environment = environment }
        process.standardInput = FileHandle.nullDevice
        let outPipe = Pipe(), errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        let out = DataBox(), err = DataBox()
        let drained = DispatchGroup()
        for (pipe, box) in [(outPipe, out), (errPipe, err)] {
            drained.enter()
            pipe.fileHandleForReading.readabilityHandler = { h in
                let d = h.availableData
                if d.isEmpty { h.readabilityHandler = nil; drained.leave() } else { box.append(d) }
            }
        }

        let timedOut = DataBox() // non-empty => timed out
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<ProcessResult, Error>) in
                process.terminationHandler = { p in
                    drained.notify(queue: .global()) {
                        if !timedOut.value.isEmpty {
                            cont.resume(throwing: ProcessRunnerError.timedOut(seconds: timeout))
                        } else {
                            cont.resume(returning: ProcessResult(
                                exitCode: p.terminationStatus,
                                stdout: String(decoding: out.value, as: UTF8.self),
                                stderr: String(decoding: err.value, as: UTF8.self)))
                        }
                    }
                }
                do { try process.run() } catch {
                    outPipe.fileHandleForReading.readabilityHandler = nil
                    errPipe.fileHandleForReading.readabilityHandler = nil
                    cont.resume(throwing: ProcessRunnerError.launchFailed(error.localizedDescription))
                    return
                }
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                    if process.isRunning { timedOut.append(Data([1])); process.terminate() }
                }
            }
        } onCancel: {
            if process.isRunning { process.terminate() }
        }
    }

    /// Streams merged stdout+stderr lines. Finishes on exit 0; otherwise throws `onFailure(exitCode, last stderr lines)`.
    /// Cancelling the consumer terminates the process.
    public static func stream(
        executable: String,
        arguments: [String],
        environment: [String: String]? = nil,
        stderrTail: Int = 20,
        onFailure: @escaping @Sendable (_ exitCode: Int32, _ stderrTail: String) -> Error
    ) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments
            if let environment { process.environment = environment }
            process.standardInput = FileHandle.nullDevice
            let outPipe = Pipe(), errPipe = Pipe()
            process.standardOutput = outPipe
            process.standardError = errPipe

            let state = StreamState(tailLimit: stderrTail)
            let drained = DispatchGroup()

            for (i, pipe) in [outPipe, errPipe].enumerated() {
                drained.enter()
                pipe.fileHandleForReading.readabilityHandler = { h in
                    let d = h.availableData
                    // yield under the lock so lines keep their order
                    state.lock.withLock {
                        if d.isEmpty {
                            h.readabilityHandler = nil
                            if let rest = state.buffers[i].flush() {
                                continuation.yield(rest)
                                if i == 1 { state.record(stderrLine: rest) }
                            }
                        } else {
                            for line in state.buffers[i].append(d) {
                                continuation.yield(line)
                                if i == 1 { state.record(stderrLine: line) }
                            }
                        }
                    }
                    if d.isEmpty { drained.leave() }
                }
            }

            process.terminationHandler = { p in
                drained.notify(queue: .global()) {
                    if p.terminationStatus == 0 {
                        continuation.finish()
                    } else {
                        let t = state.lock.withLock { state.tail.joined(separator: "\n") }
                        continuation.finish(throwing: onFailure(p.terminationStatus, t))
                    }
                }
            }
            continuation.onTermination = { @Sendable reason in
                if case .cancelled = reason, process.isRunning { process.terminate() }
            }
            do { try process.run() } catch {
                outPipe.fileHandleForReading.readabilityHandler = nil
                errPipe.fileHandleForReading.readabilityHandler = nil
                continuation.finish(throwing: ProcessRunnerError.launchFailed(error.localizedDescription))
            }
        }
    }
}
