import Testing
import Foundation
@testable import Cove
@testable import CoveKit

/// Profile create / edit flows against `MockColima`: no real VM is touched.
@MainActor
@Suite struct ProfileEditingTests {
    private func model(_ profiles: [ColimaProfile] = MockColima.sampleProfiles) -> (AppModel, MockColima) {
        let colima = MockColima(profiles: profiles)
        let m = AppModel(colima: colima, makeDocker: { _ in MockDocker() })
        return (m, colima)
    }

    /// Waits until no lifecycle action runs (the mock's start takes about a second).
    private func settle(_ m: AppModel) async {
        for _ in 0..<100 where m.vmState.isBusy || m.vmState == .unknown {
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    /// The switch itself shows the target's last known state: no "Running" moment for a
    /// stopped profile while the poll runs.
    @Test func switchingShowsKnownStateAtOnce() async {
        let (m, _) = model()
        await m.refresh()
        #expect(m.vmState == .running)
        m.selectedProfile = "work"
        #expect(m.vmState == .stopped)
        m.selectedProfile = "default"
        #expect(m.vmState == .running)
    }

    /// Only a profile's first start says it downloads an image.
    @Test func onlyFirstStartExpectsADownload() async {
        let (m, _) = model()
        await m.refresh()
        m.selectedProfile = "work"
        m.start()
        #expect(m.startProgress.downloading == false)
        await settle(m)
        m.prepareNewProfile("brandnew", startNow: true)
        #expect(m.startProgress.downloading == true)
        await settle(m)
    }

    @Test func newProfileStartsWithChosenSettings() async throws {
        let (m, colima) = model()
        await m.refresh()
        var d = ProfileDraft.defaults(hostCPUs: 8, hostMemoryGiB: 32, hostArch: "aarch64")
        d.cpus = 6; d.kubernetes = true
        m.prepareNewProfile("dev", options: d.createOptions, startNow: true)
        await settle(m)
        #expect(colima.calls.contains("start:dev"))
        let c = try #require(try await colima.config(profile: "dev"))
        #expect(c.cpus == 6 && c.kubernetes == true && c.memoryGiB == 8)
        #expect(m.selectedProfile == "dev")
    }

    @Test func newProfileWithoutStartNowWaitsForStart() async throws {
        let (m, colima) = model()
        await m.refresh()
        m.prepareNewProfile("later", options: ColimaStartOptions(cpus: 3), startNow: false)
        #expect(m.isNewProfilePending)
        #expect(!colima.calls.contains("start:later"))
        m.start()
        await settle(m)
        #expect(try await colima.config(profile: "later")?.cpus == 3)
    }

    @Test func editingRunningProfileStopsThenStarts() async throws {
        let (m, colima) = model()
        await m.refresh()
        #expect(m.vmState == .running)
        m.applyProfileChanges(ColimaStartOptions(cpus: 6, diskGiB: 120))
        await settle(m)
        #expect(colima.calls == ["stop:default:false", "start:default"])
        let c = try #require(try await colima.config(profile: "default"))
        #expect(c.cpus == 6 && c.diskGiB == 120)
        #expect(m.vmState == .running)
    }

    @Test func editingStoppedProfileOnlyStarts() async throws {
        let (m, colima) = model()
        m.selectedProfile = "work"
        await m.refresh()
        #expect(m.vmState == .stopped)
        m.applyProfileChanges(ColimaStartOptions(memoryGiB: 6))
        await settle(m)
        #expect(colima.calls == ["start:work"])
        #expect(try await colima.config(profile: "work")?.memoryGiB == 6)
    }

    @Test func mockKeepsFixedSettings() async throws {
        let (m, colima) = model()
        await m.refresh()
        m.applyProfileChanges(ColimaStartOptions(runtime: "containerd", arch: "x86_64"))
        await settle(m)
        let c = try #require(try await colima.config(profile: "default"))
        #expect(c.runtime == "docker" && c.arch == "aarch64")
    }

    /// Colima lowercases names; Cove must follow, or it loses the VM it just created.
    @Test func mixedCaseNameBecomesLowercaseProfile() async throws {
        let (m, colima) = model()
        await m.refresh()
        m.prepareNewProfile("Dev", options: ColimaStartOptions(cpus: 3), startNow: true)
        #expect(m.selectedProfile == "dev")
        await settle(m)
        await m.refresh()
        #expect(colima.calls.contains("start:dev"))
        #expect(m.selectedProfile == "dev")
        #expect(m.vmState == .running)
        #expect(m.profileNames.sorted() == ["default", "dev", "work"])
        #expect(!m.isNewProfilePending)
    }

    @Test func deleteKeepsDataUnlessAsked() async throws {
        let (m, colima) = model()
        m.selectedProfile = "work"
        await m.refresh()
        #expect(m.canDeleteProfile)
        m.requestDelete()
        #expect(m.pendingDelete == "work")
        m.confirmDelete()
        await settle(m)
        #expect(colima.calls == ["delete:work"])
        #expect(m.profiles.map(\.name) == ["default"])
        #expect(m.selectedProfile == "default")
    }

    @Test func deleteWithDataPassesFlag() async throws {
        let (m, colima) = model()
        await m.refresh()
        m.requestDelete()
        m.confirmDelete(data: true)
        await settle(m)
        #expect(colima.calls == ["delete:default:data"])
    }

    @Test func cannotDeleteUncreatedProfile() async throws {
        let (m, _) = model()
        await m.refresh()
        m.prepareNewProfile("later")
        #expect(!m.canDeleteProfile)
        m.requestDelete()
        #expect(m.pendingDelete == nil)
    }
}
