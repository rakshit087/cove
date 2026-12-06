import Foundation

/// The look of a profile's llama avatar: a gradient pair and a wool pattern, picked from the
/// profile's name so it looks random but stays the same on every launch and every Mac.
public struct ProfileAvatarStyle: Equatable, Sendable {
    /// A two-colour gradient, light end first, as 0xRRGGBB.
    public struct Palette: Equatable, Sendable {
        public let name: String
        public let light: UInt32
        public let deep: UInt32
    }

    public enum Pattern: Int, CaseIterable, Sendable {
        case stripes, dots, chevrons, checks, waves, curls
    }

    /// Bright pairs that hold on both dark and light backgrounds. The first is the app icon's
    /// lime to teal, kept for the Default profile.
    public static let palettes: [Palette] = [
        Palette(name: "lime", light: 0xE8FF66, deep: 0x0BB5B0),
        Palette(name: "coral", light: 0xFFC07A, deep: 0xFF5E62),
        Palette(name: "violet", light: 0xF5A3FF, deep: 0x8B5CF6),
        Palette(name: "sky", light: 0x7FE0FF, deep: 0x2F80ED),
        Palette(name: "amber", light: 0xFFE16B, deep: 0xFF8C1A),
        Palette(name: "mint", light: 0xB8FFC9, deep: 0x1DB97A),
        Palette(name: "rose", light: 0xFFA3C4, deep: 0xD6246E),
        Palette(name: "indigo", light: 0x6EE7F9, deep: 0x5B5BF0),
        Palette(name: "sunset", light: 0xFFD36E, deep: 0xE8505B),
        Palette(name: "lavender", light: 0xC4B5FD, deep: 0x14B8A6),
    ]

    public let palette: Palette
    public let pattern: Pattern

    /// The avatar for `profile`. "default" always gets the icon's lime; every other name gets
    /// one of the other palettes, so a new profile never looks like Default.
    public static func forProfile(_ profile: String) -> ProfileAvatarStyle {
        // FNV-1a alone barely moves its low bits between short names ("dev", "web"), so the
        // hash is mixed (the SplitMix64 finalizer) before picking.
        let h = mix(fnv1a(profile.lowercased()))
        let others = UInt64(palettes.count - 1)
        let palette = profile.lowercased() == "default" ? palettes[0] : palettes[1 + Int(h % others)]
        let pattern = Pattern.allCases[Int((h >> 17) % UInt64(Pattern.allCases.count))]
        return ProfileAvatarStyle(palette: palette, pattern: pattern)
    }

    static func mix(_ x: UInt64) -> UInt64 {
        var z = x &+ 0x9E3779B97F4A7C15
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }

    /// 64-bit FNV-1a over the UTF-8 bytes. Unlike `hashValue` it is not seeded per launch.
    public static func fnv1a(_ s: String) -> UInt64 {
        var h: UInt64 = 0xcbf29ce484222325
        for b in s.utf8 {
            h ^= UInt64(b)
            h = h &* 0x100000001b3
        }
        return h
    }
}
