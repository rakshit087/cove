import Testing
@testable import CoveKit

@Suite struct StartProgressTests {
    @Test func existingProfileDoesNotDownload() {
        let p = StartProgress.read(["INFO[0000] starting colima",
                                    "INFO[0000] starting ...                                  context=vm"],
                                   firstStart: false)
        #expect(!p.downloading)
        #expect(p.phase == "Starting the VM…")
    }

    @Test func firstStartDownloadsUntilLimaSaysOtherwise() {
        #expect(StartProgress.read([], firstStart: true).downloading)
        let reused = StartProgress.read(["INFO[0001] Using the existing instance \"colima-dev\""], firstStart: true)
        #expect(!reused.downloading)
    }

    @Test func downloadLineTurnsItOn() {
        let p = StartProgress.read(["INFO[0002] downloading disk image ...                   context=vm"],
                                   firstStart: false)
        #expect(p.downloading)
        #expect(p.phase == "Downloading the VM image…")
    }

    @Test func phaseFollowsTheLatestStep() {
        let p = StartProgress.read(["INFO[0001] creating and starting ...                    context=vm",
                                    "INFO[0030] provisioning ...                             context=docker"],
                                   firstStart: true)
        #expect(p.phase == "Setting up the container runtime…")
    }
}
