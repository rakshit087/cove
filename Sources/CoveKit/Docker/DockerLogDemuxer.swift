import Foundation

/// Turns the bytes of `GET /containers/{id}/logs` into `LogLine`s.
///
/// Non-TTY containers use Docker's multiplexed framing: an 8-byte header
/// `[stream, 0, 0, 0, len(uint32 big-endian)]` followed by `len` payload bytes.
/// TTY containers send raw bytes. `.auto` sniffs the first 4 bytes.
public struct DockerLogDemuxer: Sendable {
    public enum Mode: Sendable { case auto, multiplexed, raw }

    private var mode: Mode
    private var pending: [UInt8] = []
    private var frameStream: LogLine.Stream = .stdout
    private var frameRemaining = 0
    private var outBuf: [UInt8] = []
    private var errBuf: [UInt8] = []

    public init(mode: Mode = .auto) { self.mode = mode }

    public mutating func feed(_ data: Data) -> [LogLine] {
        pending.append(contentsOf: data)
        var lines: [LogLine] = []

        if mode == .auto {
            guard pending.count >= 4 else { return [] }
            let looksMuxed = pending[0] <= 2 && pending[1] == 0 && pending[2] == 0 && pending[3] == 0
            mode = looksMuxed ? .multiplexed : .raw
        }

        switch mode {
        case .raw, .auto:
            let bytes = pending
            pending.removeAll()
            consume(bytes[...], .stdout, into: &lines)
        case .multiplexed:
            while !pending.isEmpty {
                if frameRemaining == 0 {
                    guard pending.count >= 8 else { break }
                    frameStream = pending[0] == 2 ? .stderr : .stdout
                    frameRemaining = Int(pending[4]) << 24 | Int(pending[5]) << 16 | Int(pending[6]) << 8 | Int(pending[7])
                    pending.removeFirst(8)
                    continue
                }
                let n = min(frameRemaining, pending.count)
                consume(pending[..<n], frameStream, into: &lines)
                pending.removeFirst(n)
                frameRemaining -= n
            }
        }
        return lines
    }

    /// Emits any buffered partial line at end of stream.
    public mutating func finish() -> [LogLine] {
        var lines: [LogLine] = []
        if mode == .auto, !pending.isEmpty {
            let bytes = pending
            pending.removeAll()
            consume(bytes[...], .stdout, into: &lines)
        }
        if !outBuf.isEmpty { lines.append(LogLine(stream: .stdout, text: Self.text(outBuf[...]))) }
        if !errBuf.isEmpty { lines.append(LogLine(stream: .stderr, text: Self.text(errBuf[...]))) }
        outBuf.removeAll(); errBuf.removeAll()
        return lines
    }

    private mutating func consume(_ bytes: ArraySlice<UInt8>, _ stream: LogLine.Stream, into lines: inout [LogLine]) {
        switch stream {
        case .stdout:
            outBuf.append(contentsOf: bytes)
            while let lf = outBuf.firstIndex(of: 10) {
                lines.append(LogLine(stream: .stdout, text: Self.text(outBuf[..<lf])))
                outBuf.removeSubrange(...lf)
            }
        case .stderr:
            errBuf.append(contentsOf: bytes)
            while let lf = errBuf.firstIndex(of: 10) {
                lines.append(LogLine(stream: .stderr, text: Self.text(errBuf[..<lf])))
                errBuf.removeSubrange(...lf)
            }
        }
    }

    private static func text(_ s: ArraySlice<UInt8>) -> String {
        var s = s
        if s.last == 13 { s.removeLast() }
        return String(decoding: s, as: UTF8.self)
    }
}
