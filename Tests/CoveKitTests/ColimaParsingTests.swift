import Testing
import Foundation
@testable import CoveKit

@Suite struct ColimaParsingTests {
    @Test func parsesMultiLineNDJSON() throws {
        let text = """
        {"name":"default","status":"Running","arch":"aarch64","cpus":4,"memory":8589934592,"disk":107374182400,"address":"192.168.64.2","runtime":"docker"}
        {"name":"dev","status":"Stopped","arch":"aarch64","cpus":2}
        """
        let list = try ColimaParsing.parseProfiles(Data(text.utf8))
        #expect(list.count == 2)
        #expect(list[0].name == "default")
        #expect(list[0].isRunning)
        #expect(list[0].memory == 8_589_934_592)
        #expect(list[1].name == "dev")
        #expect(list[1].isRunning == false)
        #expect(list[1].memory == nil)
    }

    @Test func emptyOutputMeansNoProfiles() throws {
        #expect(try ColimaParsing.parseProfiles(Data()).isEmpty)
        #expect(try ColimaParsing.parseProfiles(Data("  \n\n".utf8)).isEmpty)
    }

    @Test func toleratesBlankLinesAndTrailingWhitespace() throws {
        let text = "\n{\"name\":\"a\",\"status\":\"Running\"}  \n\n   \n{\"name\":\"b\"}\t\n\n"
        let list = try ColimaParsing.parseProfiles(Data(text.utf8))
        #expect(list.map(\.name) == ["a", "b"])
    }

    @Test func malformedLineThrowsDecoding() {
        #expect(throws: ColimaError.self) {
            try ColimaParsing.parseProfiles(Data("not json\n".utf8))
        }
    }

    @Test func listThroughFakeBinary() async throws {
        let fake = try FakeColima(listOutput: "{\"name\":\"default\",\"status\":\"Running\"}\n\n{\"name\":\"x\"}\n")
        let cli = ColimaCLI(binaryPath: fake.path)
        let list = try await cli.listProfiles()
        #expect(list.map(\.name) == ["default", "x"])
        #expect(fake.calls() == ["list --json"])
    }

    @Test func listEmptyThroughFakeBinary() async throws {
        let fake = try FakeColima(listOutput: "")
        #expect(try await ColimaCLI(binaryPath: fake.path).listProfiles().isEmpty)
    }

    @Test func parsesColimaYAML() {
        let yaml = """
        # Number of CPUs to be allocated to the virtual machine.
        cpu: 4
        disk: 60
        memory: 6.5
        arch: aarch64
        runtime: containerd
        hostname: colima
        kubernetes:
          enabled: true # turned on
          version: v1.35.0+k3s1
          k3sArgs:
            - --disable=traefik
        network:
          address: true
          dns: null
        vmType: "vz"
        rosetta: false
        mountType: virtiofs
        mounts: []
        """
        let c = ColimaParsing.parseConfig(yaml)
        #expect(c == ColimaConfig(cpus: 4, memoryGiB: 6.5, diskGiB: 60, arch: "aarch64", runtime: "containerd",
                                  vmType: "vz", mountType: "virtiofs", kubernetes: true, rosetta: false,
                                  networkAddress: true))
    }

    @Test func parsesEmptyYAML() {
        #expect(ColimaParsing.parseConfig("") == ColimaConfig())
    }
}
