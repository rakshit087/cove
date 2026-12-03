import Foundation

public struct HTTPResponseHead: Equatable, Sendable {
    public var status: Int
    public var reason: String
    /// Header names lowercased. Repeated headers are joined with ", ".
    public var headers: [String: String]
    public init(status: Int, reason: String = "", headers: [String: String] = [:]) {
        self.status = status; self.reason = reason; self.headers = headers
    }
}

public enum HTTPResponseEvent: Equatable, Sendable {
    case head(HTTPResponseHead)
    case body(Data)
    case end
}

/// Incremental HTTP/1.1 response parser: status line, headers, then a `Content-Length`,
/// chunked or read-until-close body.
public struct HTTPResponseParser: Sendable {
    private enum State { case head, fixed(Int), chunked, untilClose, done }

    private var state: State = .head
    private var buffer: [UInt8] = []
    private var chunked = ChunkedDecoder()
    private let expectsBody: Bool

    public init(expectsBody: Bool = true) { self.expectsBody = expectsBody }

    public var isFinished: Bool {
        if case .done = state { return true }
        return false
    }

    public mutating func feed(_ data: Data) throws -> [HTTPResponseEvent] {
        buffer.append(contentsOf: data)
        var events: [HTTPResponseEvent] = []
        loop: while true {
            switch state {
            case .head:
                guard let end = Self.headerEnd(in: buffer) else { break loop }
                let headBytes = Array(buffer[..<end.start])
                buffer.removeSubrange(..<end.next)
                let head = try Self.parseHead(headBytes)
                // Interim responses (100 Continue etc.) carry no body; skip them.
                if (100..<200).contains(head.status), head.status != 101 { continue }
                events.append(.head(head))
                let noBody = !expectsBody || head.status == 204 || head.status == 304 || head.status == 101
                if noBody {
                    events.append(.end); state = .done
                } else if (head.headers["transfer-encoding"] ?? "").lowercased().contains("chunked") {
                    state = .chunked
                } else if let cl = head.headers["content-length"] {
                    guard let n = Int(cl.trimmingCharacters(in: .whitespaces)), n >= 0 else {
                        throw HTTPParseError.malformedHeader("content-length: \(cl)")
                    }
                    if n == 0 { events.append(.end); state = .done } else { state = .fixed(n) }
                } else {
                    state = .untilClose
                }
            case .fixed(let remaining):
                guard !buffer.isEmpty else { break loop }
                let n = min(remaining, buffer.count)
                events.append(.body(Data(buffer[..<n])))
                buffer.removeFirst(n)
                if remaining - n == 0 { events.append(.end); state = .done } else { state = .fixed(remaining - n) }
            case .chunked:
                let input = Data(buffer)
                buffer.removeAll()
                let out = try chunked.feed(input)
                if !out.isEmpty { events.append(.body(out)) }
                if chunked.isFinished { events.append(.end); state = .done }
                break loop
            case .untilClose:
                guard !buffer.isEmpty else { break loop }
                events.append(.body(Data(buffer)))
                buffer.removeAll()
                break loop
            case .done:
                buffer.removeAll()
                break loop
            }
        }
        return events
    }

    /// Call when the peer closed the connection.
    public mutating func finishEOF() throws -> [HTTPResponseEvent] {
        switch state {
        case .done: return []
        case .untilClose: state = .done; return [.end]
        case .head: throw HTTPParseError.truncated("connection closed before response headers")
        case .fixed, .chunked: throw HTTPParseError.truncated("connection closed mid-body")
        }
    }

    private static func headerEnd(in b: [UInt8]) -> (start: Int, next: Int)? {
        var i = 0
        while i < b.count {
            if b[i] == 10 {
                if i + 1 < b.count, b[i + 1] == 10 { return (i, i + 2) }
                if i + 2 < b.count, b[i + 1] == 13, b[i + 2] == 10 { return (i, i + 3) }
            }
            i += 1
        }
        return nil
    }

    private static func parseHead(_ bytes: [UInt8]) throws -> HTTPResponseHead {
        let text = String(decoding: bytes, as: UTF8.self)
        var lines = text.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "\n" || $0 == "\r\n" })
            .map { $0.hasSuffix("\r") ? String($0.dropLast()) : String($0) }
        guard !lines.isEmpty else { throw HTTPParseError.malformedStatusLine("") }
        let statusLine = lines.removeFirst()
        let parts = statusLine.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
        guard parts.count >= 2, parts[0].hasPrefix("HTTP/"), let status = Int(parts[1]) else {
            throw HTTPParseError.malformedStatusLine(statusLine)
        }
        let reason = parts.count > 2 ? String(parts[2]) : ""
        var headers: [String: String] = [:]
        for line in lines where !line.isEmpty {
            guard let colon = line.firstIndex(of: ":") else { throw HTTPParseError.malformedHeader(line) }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            headers[name] = headers[name].map { $0 + ", " + value } ?? value
        }
        return HTTPResponseHead(status: status, reason: reason, headers: headers)
    }
}
