import Foundation
import Darwin

public struct HTTPRequest: Sendable {
    public var method: String
    /// Already percent-encoded path plus optional query, e.g. `/containers/json?all=1`.
    public var target: String
    public var headers: [String: String]
    public var body: Data?

    public init(method: String, target: String, headers: [String: String] = [:], body: Data? = nil) {
        self.method = method; self.target = target; self.headers = headers; self.body = body
    }

    func serialized() -> Data {
        var head = "\(method) \(target) HTTP/1.1\r\n"
        var all = headers
        all["Host"] = all["Host"] ?? "docker"
        all["User-Agent"] = all["User-Agent"] ?? "Cove"
        all["Accept"] = all["Accept"] ?? "*/*"
        all["Connection"] = "close"
        if let body {
            all["Content-Length"] = String(body.count)
        } else if method != "GET" && method != "HEAD" && method != "DELETE" {
            all["Content-Length"] = "0"
        }
        for (k, v) in all { head += "\(k): \(v)\r\n" }
        head += "\r\n"
        var data = Data(head.utf8)
        if let body { data.append(body) }
        return data
    }
}

public struct HTTPResponse: Sendable {
    public var head: HTTPResponseHead
    public var body: Data
    public var status: Int { head.status }
}

/// Lets another thread abort a blocking request: `cancel()` shuts the socket down,
/// which unblocks a pending `read`. The request owner closes the fd.
public final class SocketHandle: @unchecked Sendable {
    private let lock = NSLock()
    private var fd: Int32 = -1
    private var cancelled = false

    public init() {}

    public var isCancelled: Bool { lock.withLock { cancelled } }

    func attach(_ fd: Int32) -> Bool {
        lock.withLock {
            if cancelled { return false }
            self.fd = fd
            return true
        }
    }

    func closeSocket() {
        lock.withLock {
            if fd >= 0 { Darwin.close(fd); fd = -1 }
        }
    }

    public func cancel() {
        lock.withLock {
            cancelled = true
            if fd >= 0 { shutdown(fd, SHUT_RDWR) }
        }
    }
}

/// Minimal blocking HTTP/1.1 client over an `AF_UNIX` stream socket.
/// One connection per request (`Connection: close`). Call from a background thread.
public struct UnixSocketHTTP: Sendable {
    public let socketPath: String

    public init(socketPath: String) { self.socketPath = socketPath }

    /// Sends `request` and invokes `onEvent` for each parsed response event until the
    /// response ends or `onEvent` returns `false`. Throws `CancellationError` if the
    /// handle was cancelled.
    public func run(_ request: HTTPRequest, handle: SocketHandle, onEvent: (HTTPResponseEvent) throws -> Bool) throws {
        let fd = try connectSocket()
        guard handle.attach(fd) else {
            Darwin.close(fd)
            throw CancellationError()
        }
        defer { handle.closeSocket() }

        try writeAll(fd, request.serialized(), handle: handle)

        var parser = HTTPResponseParser(expectsBody: request.method != "HEAD")
        var buf = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            let n = buf.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress, $0.count) }
            if n < 0 {
                if errno == EINTR { continue }
                if handle.isCancelled { throw CancellationError() }
                throw DockerError.decoding("socket read failed: \(String(cString: strerror(errno)))")
            }
            if handle.isCancelled { throw CancellationError() }
            let events: [HTTPResponseEvent]
            do {
                events = n == 0 ? try parser.finishEOF() : try parser.feed(Data(buf[..<n]))
            } catch let e as HTTPParseError {
                throw DockerError.decoding("malformed HTTP response: \(e)")
            }
            for e in events {
                if try !onEvent(e) { return }
                if e == .end { return }
            }
            if n == 0 { return }
        }
    }

    /// Buffers the whole response.
    public func perform(_ request: HTTPRequest, handle: SocketHandle = SocketHandle()) throws -> HTTPResponse {
        var head: HTTPResponseHead?
        var body = Data()
        try run(request, handle: handle) { event in
            switch event {
            case .head(let h): head = h
            case .body(let b): body.append(b)
            case .end: break
            }
            return true
        }
        guard let head else { throw DockerError.decoding("no response headers") }
        return HTTPResponse(head: head, body: body)
    }

    private func connectSocket() throws -> Int32 {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw DockerError.socketUnavailable(socketPath) }
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = Array(socketPath.utf8)
        let capacity = MemoryLayout.size(ofValue: addr.sun_path)
        guard pathBytes.count < capacity else {
            Darwin.close(fd)
            throw DockerError.socketUnavailable(socketPath)
        }
        withUnsafeMutableBytes(of: &addr.sun_path) { raw in
            raw.copyBytes(from: pathBytes)
            raw[pathBytes.count] = 0
        }
        addr.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)

        let rc = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard rc == 0 else {
            Darwin.close(fd)
            throw DockerError.socketUnavailable(socketPath)
        }
        return fd
    }

    private func writeAll(_ fd: Int32, _ data: Data, handle: SocketHandle) throws {
        try data.withUnsafeBytes { raw in
            var offset = 0
            while offset < raw.count {
                let n = Darwin.write(fd, raw.baseAddress! + offset, raw.count - offset)
                if n < 0 {
                    if errno == EINTR { continue }
                    if handle.isCancelled { throw CancellationError() }
                    throw DockerError.socketUnavailable(socketPath)
                }
                offset += n
            }
        }
    }
}
