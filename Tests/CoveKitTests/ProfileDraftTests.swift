import Testing
@testable import CoveKit

@Suite struct ProfileDraftTests {
    @Test func defaultsScaleWithTheMac() {
        let small = ProfileDraft.defaults(hostCPUs: 2, hostMemoryGiB: 8, hostArch: "aarch64")
        #expect(small.cpus == 2 && small.memoryGiB == 2 && small.diskGiB == 100)
        let big = ProfileDraft.defaults(hostCPUs: 24, hostMemoryGiB: 128, hostArch: "aarch64")
        #expect(big.cpus == 8 && big.memoryGiB == 8)
        #expect(big.runtime == "docker" && big.vmType == "vz" && big.mountType == "virtiofs")
    }

    @Test func createOptionsCarryEverySetting() {
        var d = ProfileDraft.defaults(hostCPUs: 8, hostMemoryGiB: 32, hostArch: "aarch64")
        d.kubernetes = true
        let args = ColimaCLI.startArguments(profile: "dev", options: d.createOptions)
        #expect(args == ["start", "dev", "--cpus", "4", "--memory", "8", "--disk", "100", "--runtime", "docker",
                         "--arch", "aarch64", "--vm-type", "vz", "--mount-type", "virtiofs", "--kubernetes",
                         "--vz-rosetta=false"])
    }

    @Test func foreignArchNeedsQemu() {
        var d = ProfileDraft.defaults(hostCPUs: 8, hostMemoryGiB: 32, hostArch: "aarch64")
        d.rosetta = true
        d.arch = "x86_64"
        d.normalize(hostArch: "aarch64")
        #expect(d.vmType == "qemu")
        #expect(d.mountType == "9p")
        #expect(d.rosetta == false)
    }

    @Test func initFromConfigPrefersSavedConfig() {
        let p = ColimaProfile(name: "x", cpus: 2, memory: 4 << 30, disk: 60 << 30, runtime: "docker")
        let d = ProfileDraft(config: ColimaConfig(cpus: 6, memoryGiB: 6.5, kubernetes: true), profile: p)
        #expect(d.cpus == 6 && d.memoryGiB == 7 && d.diskGiB == 60 && d.kubernetes)
    }

    @Test func changesOnlyListEditableDifferences() {
        let original = ProfileDraft(config: ColimaConfig(cpus: 2, memoryGiB: 4, diskGiB: 60, arch: "aarch64",
                                                         runtime: "docker", vmType: "vz", mountType: "virtiofs",
                                                         kubernetes: false, rosetta: false, networkAddress: true),
                                    profile: nil)
        #expect(original.changes(from: original) == nil)
        var d = original
        d.cpus = 4; d.diskGiB = 40; d.runtime = "containerd"; d.networkAddress = false
        // Smaller disk, runtime and turning the address off are not things Colima can change.
        #expect(d.changes(from: original) == ColimaStartOptions(cpus: 4))
        d.diskGiB = 80; d.kubernetes = true
        #expect(d.changes(from: original) == ColimaStartOptions(cpus: 4, diskGiB: 80, kubernetes: true))
    }
}
