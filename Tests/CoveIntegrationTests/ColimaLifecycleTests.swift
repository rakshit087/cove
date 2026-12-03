import Testing
import Foundation
@testable import CoveKit

/// Stops and restarts a real Colima VM through `ColimaCLI`. Destructive to VM uptime, so it only
/// runs when COVE_COLIMA_LIFECYCLE names the profile to cycle (e.g. COVE_COLIMA_LIFECYCLE=default).
@Suite("ColimaCLI VM lifecycle", .serialized)
struct ColimaLifecycleTests {
    static var profile: String? {
        let v = ProcessInfo.processInfo.environment["COVE_COLIMA_LIFECYCLE"]
        return (v?.isEmpty == false) ? v : nil
    }

    @Test("stop -> Stopped and socket gone; start streams logs -> Running and Docker answers",
          .enabled(if: profile != nil), .timeLimit(.minutes(5)))
    func stopThenStart() async throws {
        let profile = Self.profile!
        let cli = ColimaCLI()
        #expect(cli.binaryPath() != nil)

        try await cli.stop(profile: profile, force: false)
        let stopped = try await cli.listProfiles().first { $0.name == profile }
        #expect(stopped?.isRunning == false)
        await #expect(throws: ColimaError.notRunning(profile: profile)) {
            _ = try await cli.status(profile: profile)
        }
        #expect(try await DockerClient(socketPath: cli.dockerSocketPath(profile: profile)).ping() == false)

        var lines: [String] = []
        for try await line in cli.start(profile: profile, options: ColimaStartOptions()) { lines.append(line) }
        #expect(lines.contains { $0.contains("done") })

        let running = try await cli.listProfiles().first { $0.name == profile }
        #expect(running?.isRunning == true)
        let status = try await cli.status(profile: profile)
        let socket = (status.dockerSocket ?? "").replacingOccurrences(of: "unix://", with: "")
        #expect(try await DockerClient(socketPath: socket).ping() == true)
    }
}
