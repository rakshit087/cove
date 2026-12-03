import Foundation
import Testing
@testable import CoveKit

private let colimaEnabled: ConditionTrait = .enabled(if: ProcessInfo.processInfo.environment["COVE_COLIMA"] == "1")

@Suite("ColimaCLI")
struct ColimaCLIIntegrationTests {
    // MARK: needs real colima (COVE_COLIMA=1)

    @Test("binaryPath finds an executable colima", colimaEnabled)
    func binary() throws {
        let path = try #require(ColimaCLI().binaryPath())
        #expect(FileManager.default.isExecutableFile(atPath: path))
    }

    @Test("listProfiles returns unique, named profiles", colimaEnabled)
    func list() async throws {
        let profiles = try await withDeadline(30, "colima list") { try await ColimaCLI().listProfiles() }
        #expect(profiles.allSatisfy { !$0.name.isEmpty })
        #expect(Set(profiles.map(\.name)).count == profiles.count)
    }

    @Test("status of default is a status or notRunning", colimaEnabled)
    func statusDefault() async throws {
        let cli = ColimaCLI()
        do {
            let s = try await withDeadline(30, "colima status") { try await cli.status(profile: "default") }
            #expect(s.dockerSocket?.isEmpty == false || s.runtime != nil)
        } catch ColimaError.notRunning(let profile) {
            #expect(profile == "default")
        }
    }

    @Test("read-only smoke: socket path convention matches status", colimaEnabled)
    func smoke() async throws {
        let cli = ColimaCLI()
        #expect(cli.dockerSocketPath(profile: "default").hasSuffix("/default/docker.sock"))
        let profiles = try await cli.listProfiles()
        for p in profiles where p.isRunning {
            let s = try await cli.status(profile: p.name)
            if let sock = s.dockerSocket {
                // status reports "unix:///path"; strip scheme.
                #expect(sock.replacingOccurrences(of: "unix://", with: "") == cli.dockerSocketPath(profile: p.name))
            }
        }
    }

    // MARK: always on

    @Test("explicit nonexistent binary path: nil path and binaryNotFound errors")
    func nonexistentBinary() async throws {
        let cli = ColimaCLI(binaryPath: "/nonexistent", colimaHome: NSTemporaryDirectory() + "cove-test-colima-home")
        #expect(cli.binaryPath() == nil, "protocol: nil when not installed")
        await #expect(throws: ColimaError.binaryNotFound) { _ = try await cli.listProfiles() }
        await #expect(throws: ColimaError.binaryNotFound) { _ = try await cli.status(profile: "default") }
        await #expect(throws: ColimaError.binaryNotFound) { try await cli.stop(profile: "default", force: false) }
        await #expect(throws: ColimaError.binaryNotFound) {
            _ = try await drain(cli.start(profile: "default", options: ColimaStartOptions()), timeout: 10, label: "start")
        }
    }

    @Test("dockerSocketPath is pure and uses colimaHome")
    func socketPath() {
        let cli = ColimaCLI(binaryPath: "/nonexistent", colimaHome: "/tmp/cove-test-home")
        #expect(cli.dockerSocketPath(profile: "dev") == "/tmp/cove-test-home/dev/docker.sock")
    }
}
