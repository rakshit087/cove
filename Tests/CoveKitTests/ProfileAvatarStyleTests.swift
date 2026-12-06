import Testing
@testable import CoveKit

@Suite struct ProfileAvatarStyleTests {
    @Test func sameNameSameAvatar() {
        #expect(ProfileAvatarStyle.forProfile("dev") == ProfileAvatarStyle.forProfile("dev"))
        #expect(ProfileAvatarStyle.forProfile("Dev") == ProfileAvatarStyle.forProfile("dev"))
    }

    @Test func fnvIsStable() {
        // Known FNV-1a 64 values: the avatar must not change between launches or releases.
        #expect(ProfileAvatarStyle.fnv1a("") == 0xcbf29ce484222325)
        #expect(ProfileAvatarStyle.fnv1a("a") == 0xaf63dc4c8601ec8c)
    }

    @Test func defaultKeepsTheIconLime() {
        #expect(ProfileAvatarStyle.forProfile("default").palette.name == "lime")
        for n in ["dev", "work", "k8s", "test", "staging"] {
            #expect(ProfileAvatarStyle.forProfile(n).palette.name != "lime")
        }
    }

    @Test func shortEverydayNamesDoNotBunchUp() {
        let names = ["dev", "work", "k8s", "test", "staging", "ml", "web", "arm64", "prod", "ci"]
        #expect(Set(names.map { ProfileAvatarStyle.forProfile($0).palette.name }).count >= 6)
    }

    @Test func namesSpreadAcrossPalettesAndPatterns() {
        let styles = (0..<200).map { ProfileAvatarStyle.forProfile("profile-\($0)") }
        #expect(Set(styles.map(\.palette.name)).count == ProfileAvatarStyle.palettes.count - 1)
        #expect(Set(styles.map(\.pattern)).count == ProfileAvatarStyle.Pattern.allCases.count)
    }
}
