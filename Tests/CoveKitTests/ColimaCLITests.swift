import Testing
import Foundation
@testable import CoveKit

@Suite struct ColimaCLITests {
    // MARK: discovery

    @Test func discoveryReturnsNilWhenNothingFound() {
        let cli = ColimaCLI(discoveryCandidates: ["/nonexistent/a/colima", "/nonexistent/b/colima"],
                            discoveryPATH: "/nonexistent/c:/nonexistent/d")
        #expect(cli.binaryPath() == nil)
    }

    @Test func discoveryPicksFirstExecutableCandidate() throws {
        let a = try FakeColima(), b = try FakeColima()
        let cli = ColimaCLI(discoveryCandidates: ["/nonexistent/colima", a.path, b.path], discoveryPATH: "")
        #expect(cli.binaryPath() == a.path)
    }

    @Test func discoveryFallsBackToPATH() throws {
        let fake = try FakeColima()
        let cli = ColimaCLI(discoveryCandidates: [], discoveryPATH: "/nonexistent:" + fake.dir.path)
        #expect(cli.binaryPath() == fake.path)
    }

    @Test func nonExecutableCandidateSkipped() throws {
        let fake = try FakeColima()
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: fake.path)
        let cli = ColimaCLI(discoveryCandidates: [fake.path], discoveryPATH: "")
        #expect(cli.binaryPath() == nil)
    }

    @Test func missingBinaryThrowsBinaryNotFound() async {
        let cli = ColimaCLI(discoveryCandidates: [], discoveryPATH: "")
        await #expect(throws: ColimaError.binaryNotFound) { try await cli.listProfiles() }
    }

    // MARK: status

    @Test func statusRunning() async throws {
        let json = #"{"display_name":"colima","driver":"macOS Virtualization.Framework","arch":"aarch64","runtime":"docker","mount_type":"virtiofs","ip_address":"192.168.64.2","docker_socket":"unix:///x/docker.sock","kubernetes":false,"cpu":4,"memory":8589934592,"disk":107374182400}"#
        let fake = try FakeColima(statusJSON: json)
        let s = try await ColimaCLI(binaryPath: fake.path).status(profile: "default")
        #expect(s.cpu == 4)
        #expect(s.mountType == "virtiofs")
        #expect(s.dockerSocket == "unix:///x/docker.sock")
        #expect(fake.calls() == ["status default --json"])
    }

    @Test func statusNotRunning() async throws {
        let fake = try FakeColima()
        await #expect(throws: ColimaError.notRunning(profile: "stopped")) {
            try await ColimaCLI(binaryPath: fake.path).status(profile: "stopped")
        }
    }

    // MARK: start

    @Test func startArgumentBuilding() {
        #expect(ColimaCLI.startArguments(profile: "default", options: .init()) == ["start", "default"])
        let o = ColimaStartOptions(cpus: 4, memoryGiB: 8, diskGiB: 100, runtime: "docker", vmType: "vz",
                                   mountType: "virtiofs", kubernetes: true, rosetta: true)
        #expect(ColimaCLI.startArguments(profile: "dev", options: o) ==
            ["start", "dev", "--cpus", "4", "--memory", "8", "--disk", "100", "--runtime", "docker",
             "--vm-type", "vz", "--mount-type", "virtiofs", "--kubernetes", "--vz-rosetta"])
        let more = ColimaStartOptions(arch: "x86_64", kubernetes: false, networkAddress: true)
        #expect(ColimaCLI.startArguments(profile: "x", options: more) ==
            ["start", "x", "--arch", "x86_64", "--kubernetes=false", "--network-address"])
    }

    @Test func configReadsProfileYAML() async throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: home.appendingPathComponent("dev"), withIntermediateDirectories: true)
        try "cpu: 6\nmemory: 12\nkubernetes:\n  enabled: true\n".write(
            to: home.appendingPathComponent("dev/colima.yaml"), atomically: true, encoding: .utf8)
        let cli = ColimaCLI(colimaHome: home.path)
        let c = try await cli.config(profile: "dev")
        #expect(c?.cpus == 6)
        #expect(c?.kubernetes == true)
        #expect(try await cli.config(profile: "missing") == nil)
    }

    @Test func startStreamsLinesInOrderAndSucceeds() async throws {
        let fake = try FakeColima()
        let cli = ColimaCLI(binaryPath: fake.path)
        var lines: [String] = []
        for try await line in cli.start(profile: "default", options: .init(cpus: 4)) { lines.append(line) }
        // stdout/stderr interleaving between streams is not guaranteed; per-stream order is.
        let stderrLines = lines.filter { $0 != "from stdout" }
        #expect(stderrLines == ["starting colima", "partial line", "done step"])
        #expect(lines.contains("from stdout"))
        #expect(fake.calls() == ["start default --cpus 4"])
    }

    @Test func startFailureMapsToCommandFailed() async throws {
        let fake = try FakeColima()
        let cli = ColimaCLI(binaryPath: fake.path)
        var lines: [String] = []
        do {
            for try await line in cli.start(profile: "bad", options: .init()) { lines.append(line) }
            Issue.record("expected failure")
        } catch let ColimaError.commandFailed(command, code, stderr) {
            #expect(command == "colima start bad")
            #expect(code == 3)
            #expect(stderr.contains("boom: cannot start"))
            #expect(stderr.contains("starting colima"))
        }
        #expect(lines.contains("boom: cannot start"))
    }

    @Test func startWithoutBinaryThrows() async {
        let cli = ColimaCLI(discoveryCandidates: [], discoveryPATH: "")
        await #expect(throws: ColimaError.binaryNotFound) {
            for try await _ in cli.start(profile: "default", options: .init()) {}
        }
    }

    // MARK: stop / restart / delete

    @Test func stopPassesForceFlagOnlyWhenForced() async throws {
        let fake = try FakeColima()
        let cli = ColimaCLI(binaryPath: fake.path)
        try await cli.stop(profile: "default", force: false)
        try await cli.stop(profile: "default", force: true)
        #expect(fake.calls() == ["stop default", "stop default --force"])
    }

    @Test func restartAndDeleteArguments() async throws {
        let fake = try FakeColima()
        let cli = ColimaCLI(binaryPath: fake.path)
        try await cli.restart(profile: "dev")
        try await cli.delete(profile: "dev")
        #expect(fake.calls() == ["restart dev", "delete dev --force"])
        #expect(!fake.calls().contains { $0.contains("--data") })
        try await cli.delete(profile: "dev", data: true)
        #expect(fake.calls().last == "delete dev --force --data")
    }

    @Test func dockerSocketPathUsesColimaHome() {
        let cli = ColimaCLI(binaryPath: nil, colimaHome: "/tmp/ch")
        #expect(cli.dockerSocketPath(profile: "dev") == "/tmp/ch/dev/docker.sock")
    }
}

@Suite struct ProcessRunnerTests {
    @Test func capturesStdoutStderrAndExitCode() async throws {
        let r = try await ProcessRunner.run(executable: "/bin/sh", arguments: ["-c", "echo out; echo err >&2; exit 7"])
        #expect(r.exitCode == 7)
        #expect(r.stdout == "out\n")
        #expect(r.stderr == "err\n")
    }

    @Test func timeoutTerminatesProcess() async throws {
        await #expect(throws: ProcessRunnerError.timedOut(seconds: 0.3)) {
            try await ProcessRunner.run(executable: "/bin/sleep", arguments: ["10"], timeout: 0.3)
        }
    }

    @Test func launchFailure() async {
        await #expect(throws: ProcessRunnerError.self) {
            try await ProcessRunner.run(executable: "/nonexistent/bin", arguments: [])
        }
    }

    @Test func lineBufferHandlesPartialLines() {
        var b = LineBuffer()
        #expect(b.append(Data("ab".utf8)).isEmpty)
        #expect(b.append(Data("c\ndef\r\ng".utf8)) == ["abc", "def"])
        #expect(b.flush() == "g")
        #expect(b.flush() == nil)
    }

    @Test func cancellingStreamTerminatesProcess() async throws {
        let stream = ProcessRunner.stream(executable: "/bin/sh", arguments: ["-c", "echo hi; sleep 30"]) { _, _ in
            ColimaError.decoding("x")
        }
        let start = Date()
        let task = Task { () -> String? in
            for try await line in stream { return line }  // returning cancels the iteration
            return nil
        }
        #expect(try await task.value == "hi")
        #expect(Date().timeIntervalSince(start) < 5)
    }
}
