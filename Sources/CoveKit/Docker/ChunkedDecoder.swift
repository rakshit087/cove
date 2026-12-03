import Foundation

public enum HTTPParseError: Error, Equatable, Sendable {
    case malformedStatusLine(String)
    case malformedHeader(String)
    case invalidChunk(String)
    case truncated(String)
}

/// Incremental decoder for `Transfer-Encoding: chunked` bodies. Feed raw bytes as they
/// arrive (chunks may be split anywhere); get back decoded payload bytes.
public struct ChunkedDecoder: Sendable {
    private enum State { case sizeLine, data(Int), dataEnd, trailer, done }

    private var state: State = .sizeLine
    private var buffer: [UInt8] = []

    public init() {}

    /// True once the terminating zero-size chunk and trailers were consumed.
    public var isFinished: Bool {
        if case .done = state { return true }
        return false
    }

    public mutating func feed(_ data: Data) throws -> Data {
        buffer.append(contentsOf: data)
        var out = Data()
        loop: while true {
            switch state {
            case .sizeLine:
                guard let lf = buffer.firstIndex(of: 10) else { break loop }
                var line = Array(buffer[..<lf])
                buffer.removeSubrange(...lf)
                if line.last == 13 { line.removeLast() }
                if let semi = line.firstIndex(of: 59) { line = Array(line[..<semi]) }
                let text = String(decoding: line, as: UTF8.self).trimmingCharacters(in: .whitespaces)
                guard let size = Int(text, radix: 16), size >= 0 else {
                    throw HTTPParseError.invalidChunk("bad chunk size '\(text)'")
                }
                state = size == 0 ? .trailer : .data(size)
            case .data(let remaining):
                guard !buffer.isEmpty else { break loop }
                let n = min(remaining, buffer.count)
                out.append(contentsOf: buffer[..<n])
                buffer.removeFirst(n)
                state = remaining - n == 0 ? .dataEnd : .data(remaining - n)
            case .dataEnd:
                guard buffer.count >= 2 else { break loop }
                guard buffer[0] == 13, buffer[1] == 10 else {
                    throw HTTPParseError.invalidChunk("missing CRLF after chunk data")
                }
                buffer.removeFirst(2)
                state = .sizeLine
            case .trailer:
                guard let lf = buffer.firstIndex(of: 10) else { break loop }
                var line = Array(buffer[..<lf])
                buffer.removeSubrange(...lf)
                if line.last == 13 { line.removeLast() }
                if line.isEmpty { state = .done; buffer.removeAll() }
            case .done:
                break loop
            }
        }
        return out
    }
}
