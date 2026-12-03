import Foundation
import Testing
@testable import CoveKit

private let enabled: ConditionTrait = .enabled(if: IntegrationEnv.dockerSocket != nil)
private func client() -> DockerClient { DockerClient(socketPath: IntegrationEnv.dockerSocket!) }

private func cleanLine(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }

private func expectHTTP(_ status: Int, sourceLocation: SourceLocation = #_sourceLocation,
                        _ op: @escaping @Sendable () async throws -> Void) async {
    do {
        try await op()
        Issue.record("expected DockerError.http(\(status)) but call succeeded", sourceLocation: sourceLocation)
    } catch DockerError.http(let s, _) {
        #expect(s == status, sourceLocation: sourceLocation)
    } catch {
        Issue.record("expected DockerError.http(\(status)) got \(error)", sourceLocation: sourceLocation)
    }
}

/// Expects `op` to throw a real error (anything but the stub's `notImplemented`).
private func expectRealFailure(_ label: String, sourceLocation: SourceLocation = #_sourceLocation,
                               _ op: @escaping @Sendable () async throws -> Void) async {
    do {
        try await op()
        Issue.record("\(label): expected an error but call succeeded", sourceLocation: sourceLocation)
    } catch DockerError.notImplemented(let what) {
        Issue.record("\(label): got notImplemented(\(what))", sourceLocation: sourceLocation)
    } catch {
        // any other error is the expected outcome
    }
}

/// All tests share one daemon and one name prefix, so run them one at a time.
@Suite("DockerClient against a real daemon", .serialized)
struct DockerClientIntegrationTests {
    init() { DockerCLI.cleanup() }

    // MARK: ping

    @Test("ping returns true", enabled)
    func ping() async throws {
        let c = client()
        let ok = try await withDeadline(15, "ping") { try await c.ping() }
        #expect(ok)
    }

    @Test("ping on a missing socket fails (false or socketUnavailable)", enabled)
    func pingBadSocket() async throws {
        let c = DockerClient(socketPath: "/nonexistent/cove-test.sock")
        do {
            let ok = try await withDeadline(15, "ping bad socket") { try await c.ping() }
            #expect(ok == false)
        } catch DockerError.socketUnavailable {
            // acceptable
        } catch DockerError.notImplemented(let what) {
            Issue.record("ping: got notImplemented(\(what))")
        }
    }

    // MARK: images

    @Test("pullImage busybox finishes without error and the image is listed", enabled)
    func pullImage() async throws {
        let c = client()
        let progress = try await drain(c.pullImage(reference: "busybox:latest"), timeout: 180, label: "pull busybox")
        #expect(!progress.isEmpty)
        #expect(progress.allSatisfy { $0.error == nil }, "pull reported error: \(progress.compactMap(\.error))")
        let images = try await withDeadline(15, "listImages") { try await c.listImages() }
        #expect(images.contains { $0.repoTags.contains("busybox:latest") })
    }

    @Test("pullImage of a nonexistent image throws", enabled)
    func pullMissingImage() async throws {
        let c = client()
        await expectRealFailure("pull missing") {
            _ = try await drain(c.pullImage(reference: "cove-test-does-not-exist-zzz:latest"), timeout: 60, label: "pull missing")
        }
    }

    // MARK: container lifecycle

    @Test("listContainers(all:) shows name, state, labels", enabled)
    func listContainers() async throws {
        let c = client()
        let name = uniqueName("list")
        defer { DockerCLI.cleanup() }
        let id = try DockerCLI.runLooper(name: name, labels: ["cove.test": "1", "com.docker.compose.project": "cove-test-proj"])

        let running = try await withDeadline(15, "list running") { try await c.listContainers(all: false) }
        let r = try #require(running.first { $0.id == id })
        #expect(r.displayName == name)
        #expect(r.state == "running")
        #expect(r.isRunning)
        #expect(r.names.first == "/\(name)")
        #expect(r.labels["cove.test"] == "1")
        #expect(r.composeProject == "cove-test-proj")
        #expect(r.image == "busybox:latest" || r.image == "busybox")
        #expect(r.created > 0)

        try DockerCLI.run(["stop", name])
        let stoppedOnly = try await withDeadline(15, "list running after stop") { try await c.listContainers(all: false) }
        #expect(!stoppedOnly.contains { $0.id == id })
        let all = try await withDeadline(15, "list all") { try await c.listContainers(all: true) }
        let s = try #require(all.first { $0.id == id })
        #expect(s.state == "exited")
        #expect(!s.isRunning)
    }

    @Test("inspectContainer returns expected fields", enabled)
    func inspect() async throws {
        let c = client()
        let name = uniqueName("inspect")
        defer { DockerCLI.cleanup() }
        let id = try DockerCLI.runLooper(name: name, labels: ["cove.test": "inspect"])
        let d = try await withDeadline(15, "inspect") { try await c.inspectContainer(id: id) }
        #expect(d.id == id)
        #expect(d.name == "/\(name)")
        #expect(d.state?.running == true)
        #expect(d.state?.status == "running")
        #expect(d.state?.startedAt?.isEmpty == false)
        #expect(d.config?.tty == false)
        #expect(d.config?.labels?["cove.test"] == "inspect")
        #expect(d.config?.cmd?.first == "sh")
        #expect(d.config?.cmd?.contains(DockerCLI.loopScript) == true)
        #expect(d.networkSettings?.networks?.isEmpty == false)
        // Also works by name.
        let byName = try await withDeadline(15, "inspect by name") { try await c.inspectContainer(id: name) }
        #expect(byName.id == id)
    }

    @Test("inspect of a missing container throws http 404", enabled)
    func inspectMissing() async {
        let c = client()
        await expectHTTP(404) { _ = try await c.inspectContainer(id: "cove-test-no-such-container") }
    }

    @Test("stop -> exited, start -> running, restart -> new start time, remove(force) -> gone", enabled)
    func lifecycle() async throws {
        let c = client()
        let name = uniqueName("life")
        defer { DockerCLI.cleanup() }
        let id = try DockerCLI.runLooper(name: name)

        try await withDeadline(40, "stop") { try await c.stopContainer(id: id) }
        var d = try await c.inspectContainer(id: id)
        #expect(d.state?.status == "exited")
        #expect(d.state?.running == false)

        try await withDeadline(20, "start") { try await c.startContainer(id: id) }
        d = try await c.inspectContainer(id: id)
        #expect(d.state?.status == "running")
        let firstStart = d.state?.startedAt

        try await Task.sleep(nanoseconds: 1_100_000_000)
        try await withDeadline(40, "restart") { try await c.restartContainer(id: id) }
        d = try await c.inspectContainer(id: id)
        #expect(d.state?.status == "running")
        #expect(d.state?.startedAt != firstStart)

        // Remove while running requires force.
        try await withDeadline(40, "remove force") { try await c.removeContainer(id: id, force: true) }
        let all = try await c.listContainers(all: true)
        #expect(!all.contains { $0.id == id })
        await expectHTTP(404) { _ = try await c.inspectContainer(id: id) }
    }

    @Test("removeContainer without force on a running container throws", enabled)
    func removeRunningWithoutForce() async throws {
        let c = client()
        let name = uniqueName("noforce")
        defer { DockerCLI.cleanup() }
        let id = try DockerCLI.runLooper(name: name)
        await expectRealFailure("remove running without force") { try await c.removeContainer(id: id, force: false) }
        let all = try await c.listContainers(all: false)
        #expect(all.contains { $0.id == id })
    }

    @Test("start of a missing container throws http 404", enabled)
    func startMissing() async {
        let c = client()
        await expectHTTP(404) { try await c.startContainer(id: "cove-test-no-such-container") }
    }

    // MARK: logs

    @Test("logs(follow:false) returns stdout and stderr with correct tags", enabled)
    func logsSnapshot() async throws {
        let c = client()
        let name = uniqueName("logs")
        defer { DockerCLI.cleanup() }
        let id = try DockerCLI.runLooper(name: name)
        try await Task.sleep(nanoseconds: 1_500_000_000)  // ~7 iterations
        let lines = try await drain(c.logs(id: id, tail: 100, follow: false), timeout: 20, label: "logs snapshot")
        let out = lines.filter { $0.stream == .stdout }
        let err = lines.filter { $0.stream == .stderr }
        #expect(!out.isEmpty && !err.isEmpty, "got \(out.count) stdout, \(err.count) stderr")
        #expect(out.allSatisfy { cleanLine($0.text).hasPrefix("out-") }, "stdout lines: \(out.map(\.text))")
        #expect(err.allSatisfy { cleanLine($0.text).hasPrefix("err-") }, "stderr lines: \(err.map(\.text))")
        #expect(cleanLine(out.first?.text ?? "") == "out-0")
        #expect(cleanLine(err.first?.text ?? "") == "err-0")
        // Text must not carry the 8-byte multiplex header.
        #expect(lines.allSatisfy { !$0.text.unicodeScalars.contains { $0.value < 9 } })
    }

    @Test("logs honour tail", enabled)
    func logsTail() async throws {
        let c = client()
        let name = uniqueName("tail")
        defer { DockerCLI.cleanup() }
        let id = try DockerCLI.runLooper(name: name)
        try await Task.sleep(nanoseconds: 1_500_000_000)
        let lines = try await drain(c.logs(id: id, tail: 4, follow: false), timeout: 20, label: "logs tail")
        #expect(lines.count == 4, "tail:4 returned \(lines.count) lines")
    }

    @Test("logs(follow:true) streams new lines; cancelling ends it promptly", enabled)
    func logsFollow() async throws {
        let c = client()
        let name = uniqueName("follow")
        defer { DockerCLI.cleanup() }
        let id = try DockerCLI.runLooper(name: name)

        let box = LineBox()
        let consumer = Task {
            do {
                for try await line in c.logs(id: id, tail: 0, follow: true) { box.add(line) }
            } catch { box.fail(error) }
        }
        try await waitUntil(15, "follow delivers new stdout+stderr lines") {
            if let e = box.error { throw e }
            let s = box.snapshot()
            return s.contains { $0.stream == .stdout } && s.contains { $0.stream == .stderr } && s.count >= 4
        }
        let before = box.snapshot().count
        try await Task.sleep(nanoseconds: 1_000_000_000)
        #expect(box.snapshot().count > before, "stream stopped delivering")

        consumer.cancel()
        // Cancellation must end the consuming task promptly even though the container keeps logging.
        try await withDeadline(3, "consumer ends after cancel") { await consumer.value }
        let afterCancel = box.snapshot().count
        try await Task.sleep(nanoseconds: 800_000_000)
        #expect(box.snapshot().count == afterCancel, "lines still delivered after cancel")
    }

    @Test("TTY container logs decode as raw lines", enabled)
    func logsTTY() async throws {
        let c = client()
        let name = uniqueName("tty")
        defer { DockerCLI.cleanup() }
        let id = try DockerCLI.runLooper(name: name, tty: true)
        let d = try await c.inspectContainer(id: id)
        #expect(d.config?.tty == true)
        try await Task.sleep(nanoseconds: 1_500_000_000)
        let lines = try await drain(c.logs(id: id, tail: 100, follow: false), timeout: 20, label: "tty logs")
        let texts = lines.map { cleanLine($0.text) }.filter { !$0.isEmpty }
        #expect(texts.count >= 4, "tty lines: \(texts)")
        #expect(texts.allSatisfy { $0.range(of: "^(out|err)-[0-9]+$", options: .regularExpression) != nil }, "unexpected tty lines: \(texts)")
        #expect(texts.first == "out-0")
    }

    // MARK: events

    @Test("events() delivers container start and die; cancel ends the stream", enabled)
    func events() async throws {
        let c = client()
        let name = uniqueName("events")
        defer { DockerCLI.cleanup() }

        let box = EventBox()
        let consumer = Task {
            do { for try await e in c.events() { box.add(e) } } catch { box.fail(error) }
        }
        // Let the subscription establish before generating events.
        try await Task.sleep(nanoseconds: 800_000_000)

        let id = try DockerCLI.runLooper(name: name)
        try await waitUntil(8, "container start event") {
            if let e = box.error { throw e }
            return box.snapshot().contains { $0.type == "container" && $0.action == "start" && $0.actor?.id == id }
        }
        let start = try #require(box.snapshot().first { $0.action == "start" && $0.actor?.id == id })
        #expect(start.actor?.attributes?["name"] == name)
        #expect((start.time ?? 0) > 0)

        try DockerCLI.run(["stop", name])
        try await waitUntil(8, "container die event") {
            if let e = box.error { throw e }
            return box.snapshot().contains { $0.type == "container" && $0.action == "die" && $0.actor?.id == id }
        }

        consumer.cancel()
        try await withDeadline(3, "events consumer ends after cancel") { await consumer.value }
    }

    // MARK: volumes

    @Test("volume create / list / remove", enabled)
    func volumes() async throws {
        let c = client()
        let name = "\(testPrefix)vol"
        defer { DockerCLI.cleanup() }
        let v = try await withDeadline(15, "createVolume") { try await c.createVolume(name: name) }
        #expect(v.name == name)
        #expect(v.driver == "local")
        let listed = try await c.listVolumes()
        #expect(listed.contains { $0.name == name })
        try await withDeadline(15, "removeVolume") { try await c.removeVolume(name: name, force: false) }
        let after = try await c.listVolumes()
        #expect(!after.contains { $0.name == name })
        await expectHTTP(404) { try await c.removeVolume(name: name, force: false) }
    }

    // MARK: networks

    @Test("network create / list / remove", enabled)
    func networks() async throws {
        let c = client()
        let name = "\(testPrefix)net"
        defer { DockerCLI.cleanup() }
        try await withDeadline(15, "createNetwork") { try await c.createNetwork(name: name) }
        let net = try #require(try await c.listNetworks().first { $0.name == name })
        #expect(!net.id.isEmpty)
        #expect(net.isBuiltIn == false)
        try await withDeadline(15, "removeNetwork") { try await c.removeNetwork(id: net.id) }
        let after = try await c.listNetworks()
        #expect(!after.contains { $0.name == name })
    }

    @Test("removing the built-in bridge network throws", enabled)
    func removeBridge() async throws {
        let c = client()
        let bridge = try #require(try await c.listNetworks().first { $0.name == "bridge" })
        #expect(bridge.isBuiltIn)
        await expectRealFailure("remove bridge") { try await c.removeNetwork(id: bridge.id) }
        #expect(try await c.listNetworks().contains { $0.name == "bridge" })
    }
}

private final class Collector<T>: @unchecked Sendable {
    private let lock = NSLock(); private var items: [T] = []; private var err: Error?
    func add(_ x: T) { lock.lock(); items.append(x); lock.unlock() }
    func fail(_ e: Error) { lock.lock(); err = e; lock.unlock() }
    var error: Error? { lock.lock(); defer { lock.unlock() }; return err }
    func snapshot() -> [T] { lock.lock(); defer { lock.unlock() }; return items }
}
private typealias LineBox = Collector<LogLine>
private typealias EventBox = Collector<DockerEvent>
