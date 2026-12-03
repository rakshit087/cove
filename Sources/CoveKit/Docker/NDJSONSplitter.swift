import Foundation

/// Splits a byte stream of newline-delimited JSON into complete lines.
/// Partial trailing data is buffered until its newline arrives.
public struct NDJSONSplitter: Sendable {
    private var buffer: [UInt8] = []

    public init() {}

    /// Returns complete, non-blank lines (without the newline / trailing CR).
    public mutating func feed(_ data: Data) -> [Data] {
        buffer.append(contentsOf: data)
        var lines: [Data] = []
        while let lf = buffer.firstIndex(of: 10) {
            let line = Self.trimmed(buffer[..<lf])
            buffer.removeSubrange(...lf)
            if !line.isEmpty { lines.append(line) }
        }
        return lines
    }

    /// Flushes a final line that had no trailing newline.
    public mutating func finish() -> [Data] {
        let line = Self.trimmed(buffer[...])
        buffer.removeAll()
        return line.isEmpty ? [] : [line]
    }

    private static func trimmed(_ s: ArraySlice<UInt8>) -> Data {
        var s = s
        while let l = s.last, l == 13 || l == 32 || l == 9 { s.removeLast() }
        while let f = s.first, f == 32 || f == 9 { s.removeFirst() }
        return Data(s)
    }
}
