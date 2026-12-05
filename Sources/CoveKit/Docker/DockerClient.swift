import Foundation

/// Docker Engine API client over a Unix domain socket (e.g. ~/.colima/default/docker.sock).
/// Thin: request building and error mapping only; parsing lives in the Docker/* helper types.
public final class DockerClient: DockerAPI, @unchecked Sendable {
    public let socketPath: String
    private let transport: UnixSocketHTTP
    /// Concurrent so long-lived streams (events, log follow) never starve short requests.
    private let queue = DispatchQueue(label: "cove.docker.io", qos: .userInitiated, attributes: .concurrent)

    public init(socketPath: String) {
        self.socketPath = socketPath
        self.transport = UnixSocketHTTP(socketPath: socketPath)
    }

    // MARK: Request plumbing

    static func encodePath(_ s: String) -> String {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }

    static func encodeQueryValue(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")) ?? s
    }

    static func target(_ path: String, _ query: [(String, String)] = []) -> String {
        guard !query.isEmpty else { return path }
        return path + "?" + query.map { "\($0.0)=\(encodeQueryValue($0.1))" }.joined(separator: "&")
    }

    static func errorMessage(status: Int, reason: String, body: Data) -> String {
        if let obj = try? JSONSerialization.jsonObject(with: body) as? [String: Any], let m = obj["message"] as? String {
            return m
        }
        let text = String(decoding: body, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? reason : text
    }

    private func perform(_ request: HTTPRequest) async throws -> HTTPResponse {
        let handle = SocketHandle()
        let transport = self.transport
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<HTTPResponse, Error>) in
                queue.async {
                    do { cont.resume(returning: try transport.perform(request, handle: handle)) }
                    catch { cont.resume(throwing: error) }
                }
            }
        } onCancel: {
            handle.cancel()
        }
    }

    /// Runs a request and throws `DockerError.http` unless the status is 2xx (or in `allow`).
    @discardableResult
    private func send(_ method: String, _ path: String, query: [(String, String)] = [],
                      json: Data? = nil, allow: Set<Int> = []) async throws -> HTTPResponse {
        var headers: [String: String] = [:]
        if json != nil { headers["Content-Type"] = "application/json" }
        let req = HTTPRequest(method: method, target: Self.target(path, query), headers: headers, body: json)
        let res = try await perform(req)
        guard (200..<300).contains(res.status) || allow.contains(res.status) else {
            throw DockerError.http(status: res.status, message: Self.errorMessage(status: res.status, reason: res.head.reason, body: res.body))
        }
        return res
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do { return try JSONDecoder().decode(T.self, from: data) }
        catch { throw DockerError.decoding("\(T.self): \(error)") }
    }

    private func get<T: Decodable>(_ path: String, query: [(String, String)] = [], as type: T.Type) async throws -> T {
        try decode(T.self, from: try await send("GET", path, query: query).body)
    }

    /// Runs a long-lived request on the IO queue. `process` receives each 2xx body slice and
    /// yields elements; `finish` flushes at end of body. Non-2xx ends the stream with
    /// `DockerError.http`. Terminating the consumer shuts the socket down.
    private func stream<T: Sendable>(
        _ request: HTTPRequest,
        process: @escaping (Data, (T) -> Void) throws -> Void,
        finish: @escaping ((T) -> Void) throws -> Void = { _ in }
    ) -> AsyncThrowingStream<T, Error> {
        let transport = self.transport
        return AsyncThrowingStream { cont in
            let handle = SocketHandle()
            cont.onTermination = { _ in handle.cancel() }
            queue.async {
                var head: HTTPResponseHead?
                var errBody = Data()
                let emit: (T) -> Void = { cont.yield($0) }
                do {
                    try transport.run(request, handle: handle) { event in
                        switch event {
                        case .head(let h):
                            head = h
                        case .body(let b):
                            if let h = head, (200..<300).contains(h.status) { try process(b, emit) } else { errBody.append(b) }
                        case .end:
                            guard let h = head else { break }
                            if (200..<300).contains(h.status) {
                                try finish(emit)
                            } else {
                                throw DockerError.http(status: h.status, message: Self.errorMessage(status: h.status, reason: h.reason, body: errBody))
                            }
                        }
                        return true
                    }
                    cont.finish()
                } catch is CancellationError {
                    cont.finish()
                } catch {
                    cont.finish(throwing: error)
                }
            }
        }
    }

    // MARK: Daemon

    /// `false` when the socket is missing or refuses connections; other errors throw.
    public func ping() async throws -> Bool {
        do {
            let res = try await perform(HTTPRequest(method: "GET", target: "/_ping"))
            return (200..<300).contains(res.status)
        } catch DockerError.socketUnavailable {
            return false
        }
    }

    // MARK: Containers

    public func listContainers(all: Bool) async throws -> [ContainerSummary] {
        try await get("/containers/json", query: [("all", all ? "1" : "0")], as: [ContainerSummary].self)
    }

    public func inspectContainer(id: String) async throws -> ContainerDetail {
        try await get("/containers/\(Self.encodePath(id))/json", as: ContainerDetail.self)
    }

    public func stats(id: String) async throws -> ContainerStats {
        try await get("/containers/\(Self.encodePath(id))/stats", query: [("stream", "false")], as: ContainerStats.self)
    }

    public func containerSize(id: String) async throws -> ContainerSize {
        try await get("/containers/\(Self.encodePath(id))/json", query: [("size", "1")], as: ContainerSize.self)
    }

    public func startContainer(id: String) async throws {
        try await send("POST", "/containers/\(Self.encodePath(id))/start", allow: [304])
    }

    public func stopContainer(id: String) async throws {
        try await send("POST", "/containers/\(Self.encodePath(id))/stop", allow: [304])
    }

    public func restartContainer(id: String) async throws {
        try await send("POST", "/containers/\(Self.encodePath(id))/restart", allow: [304])
    }

    public func removeContainer(id: String, force: Bool) async throws {
        try await send("DELETE", "/containers/\(Self.encodePath(id))", query: [("force", force ? "1" : "0")])
    }

    /// Non-TTY containers use Docker's multiplexed framing, TTY ones raw bytes; the demuxer sniffs which.
    public func logs(id: String, tail: Int, follow: Bool) -> AsyncThrowingStream<LogLine, Error> {
        let target = Self.target("/containers/\(Self.encodePath(id))/logs", [
            ("stdout", "1"), ("stderr", "1"),
            ("tail", tail > 0 ? String(tail) : "all"),
            ("follow", follow ? "1" : "0"),
        ])
        var demux = DockerLogDemuxer()
        return stream(HTTPRequest(method: "GET", target: target)) { data, emit in
            for line in demux.feed(data) { emit(line) }
        } finish: { emit in
            for line in demux.finish() { emit(line) }
        }
    }

    // MARK: Images

    public func listImages() async throws -> [ImageSummary] {
        try await get("/images/json", as: [ImageSummary].self)
    }

    public func removeImage(id: String, force: Bool) async throws {
        try await send("DELETE", "/images/\(Self.encodePath(id))", query: [("force", force ? "1" : "0")])
    }

    /// Splits `repo[:tag]` / `repo@sha256:...` (registry ports respected) into `fromImage` and `tag`.
    static func splitImageReference(_ ref: String) -> (image: String, tag: String?) {
        if ref.contains("@") { return (ref, nil) }
        let lastSlash = ref.lastIndex(of: "/") ?? ref.startIndex
        if let colon = ref[lastSlash...].lastIndex(of: ":") {
            return (String(ref[..<colon]), String(ref[ref.index(after: colon)...]))
        }
        return (ref, "latest")
    }

    /// NDJSON progress. A message carrying `error` is yielded, then ends the stream with an error.
    public func pullImage(reference: String) -> AsyncThrowingStream<PullProgress, Error> {
        let (image, tag) = Self.splitImageReference(reference)
        var query = [("fromImage", image)]
        if let tag { query.append(("tag", tag)) }
        var splitter = NDJSONSplitter()
        let handleLines: ([Data], (PullProgress) -> Void) throws -> Void = { lines, emit in
            for line in lines {
                guard let p = try? JSONDecoder().decode(PullProgress.self, from: line) else { continue }
                emit(p)
                if let err = p.error, !err.isEmpty { throw DockerError.http(status: 500, message: err) }
            }
        }
        return stream(HTTPRequest(method: "POST", target: Self.target("/images/create", query))) { data, emit in
            try handleLines(splitter.feed(data), emit)
        } finish: { emit in
            try handleLines(splitter.finish(), emit)
        }
    }

    // MARK: Volumes

    public func listVolumes() async throws -> [DockerVolume] {
        try await get("/volumes", as: VolumeListResponse.self).volumes ?? []
    }

    public func createVolume(name: String) async throws -> DockerVolume {
        let body = try JSONSerialization.data(withJSONObject: ["Name": name])
        return try decode(DockerVolume.self, from: try await send("POST", "/volumes/create", json: body).body)
    }

    public func removeVolume(name: String, force: Bool) async throws {
        try await send("DELETE", "/volumes/\(Self.encodePath(name))", query: [("force", force ? "1" : "0")])
    }

    // MARK: Networks

    public func listNetworks() async throws -> [DockerNetwork] {
        try await get("/networks", as: [DockerNetwork].self)
    }

    public func createNetwork(name: String) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["Name": name])
        try await send("POST", "/networks/create", json: body)
    }

    public func removeNetwork(id: String) async throws {
        try await send("DELETE", "/networks/\(Self.encodePath(id))")
    }

    // MARK: Events

    /// Long-lived NDJSON stream. Malformed lines are skipped.
    public func events() -> AsyncThrowingStream<DockerEvent, Error> {
        var splitter = NDJSONSplitter()
        let handleLines: ([Data], (DockerEvent) -> Void) -> Void = { lines, emit in
            for line in lines {
                if let e = try? JSONDecoder().decode(DockerEvent.self, from: line) { emit(e) }
            }
        }
        return stream(HTTPRequest(method: "GET", target: "/events")) { data, emit in
            handleLines(splitter.feed(data), emit)
        } finish: { emit in
            handleLines(splitter.finish(), emit)
        }
    }
}
