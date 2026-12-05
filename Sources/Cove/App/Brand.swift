import AppKit
import SwiftUI

/// Colima brand colors and Cove's icon art.
///
/// Colima's logo is black line art with lime-green container crates (#B6D446).
/// Cove uses that lime as its accent, darkened where white text sits on it.
enum Brand {
    /// Colima logo lime. Art and status dots on dark backgrounds.
    static let lime = NSColor(srgbRed: 0xB6 / 255, green: 0xD4 / 255, blue: 0x46 / 255, alpha: 1)
    /// Lime crate detail lines.
    static let limeShade = NSColor(srgbRed: 0x6E / 255, green: 0x8A / 255, blue: 0x1C / 255, alpha: 1)
    /// Logo black.
    static let ink = NSColor(srgbRed: 0x12 / 255, green: 0x13 / 255, blue: 0x10 / 255, alpha: 1)

    /// App accent. Dark enough for white text on prominent buttons (4.8:1 light, 3.8:1 dark).
    static let accent = Color(nsColor: dynamic(light: 0x5C7D12, dark: 0x6A8F16))
    /// "Running" status dot: brand lime, darkened in light mode so it shows on white.
    static let running = Color(nsColor: dynamic(light: 0x7E9F24, dark: 0xB6D446))

    /// Selected sidebar row: Colima lime at about 20% as the fill, with `selectionText` for the
    /// icon and title (lime in dark mode, deep olive in light mode, both above 4.5:1 on the fill).
    static let selection = Color(nsColor: lime)
    static let selectionText = Color(nsColor: dynamic(light: 0x4A6610, dark: 0xC6E25A))
    /// Monochrome icons (row glyphs, status dots): white in dark mode, black in light mode.
    static let icon = Color.primary
    /// Container status dots: a calm system-like green for running, amber for paused or
    /// restarting. Stopped dots stay a hollow `icon` ring.
    static let statusRunning = Color(nsColor: dynamic(light: 0x248A3D, dark: 0x32D74B))
    static let statusWarning = Color(nsColor: dynamic(light: 0xB25000, dark: 0xFF9F0A))
    /// Neutral tile behind a monochrome glyph (container rows).
    static let iconTile = Color.primary.opacity(0.12)

    /// Text styles beyond the system ones. Use these instead of building fonts in place.
    enum Typography {
        /// IDs, paths, addresses, commands in rows and tables.
        static let code = Font.body.monospaced()
        /// Log lines, environment entries and other dense monospaced text.
        static let codeSmall = Font.caption.monospaced()
        /// Label above a text field in a sheet.
        static let fieldLabel = Font.callout.weight(.medium)
        /// Help or validation text under a field.
        static let fieldNote = Font.caption
    }

    /// Spacing and size tokens shared by every screen. Use these instead of literal numbers.
    enum Metrics {
        /// Horizontal inset of bars, headers and footers above or below a list.
        static let barPaddingH: CGFloat = 12
        /// Vertical inset of those bars.
        static let barPaddingV: CGFloat = 8
        /// Gap between controls inside a bar.
        static let barSpacing: CGFloat = 8
        /// Square box every icon-only control's symbol is drawn in, so the capsules line up.
        static let controlIcon: CGFloat = 16
        /// Size of a large glass icon capsule (what `.glass` + `.large` draws), for controls
        /// such as menus that cannot take the glass button style and draw their own capsule.
        static let glassControl = CGSize(width: 44, height: 28)
        /// Inner padding of a search or filter capsule.
        static let fieldPaddingH: CGFloat = 10
        static let fieldPaddingV: CGFloat = 6
        /// Widest a search or filter field grows on wide windows.
        static let searchMaxWidth: CGFloat = 360
        /// Fixed slot for a leading status dot or badge icon in rows, so names line up.
        static let leadingSlot: CGFloat = 14
        /// Detail-pane header inset.
        static let detailPaddingH: CGFloat = 16
        static let detailPaddingV: CGFloat = 12
        /// Sheets: outer padding, gap between sections, fixed widths.
        static let sheetPadding: CGFloat = 20
        static let sheetSpacing: CGFloat = 16
        static let sheetWidth: CGFloat = 440
        static let sheetWidthWide: CGFloat = 500
        /// Corner radius of small boxes (code snippets, log panes).
        static let cornerRadius: CGFloat = 8
        /// Sidebar rows: height, inner padding, corner radius, and the fixed icon box and gap
        /// so every title starts at the same x.
        static let sidebarRowHeight: CGFloat = 28
        static let sidebarRowPaddingH: CGFloat = 8
        static let sidebarRowRadius: CGFloat = 6
        static let sidebarIconSize: CGFloat = 13
        static let sidebarIconBox: CGFloat = 18
        static let sidebarIconGap: CGFloat = 8
        /// Content height of a Containers list row (tile, or name over image); group rows use it
        /// too so both kinds are the same height, with `listRowPaddingV` above and below.
        static let listRowContent: CGFloat = 36
        static let listRowPaddingV: CGFloat = 8
        /// Fixed width of the Containers list beside its detail pane (not resizable).
        static let containerListWidth: CGFloat = 360
        /// Size of status dots.
        static let dot: CGFloat = 8
        /// Stat cards: smallest width before the grid wraps, gap, inner padding; and the widest
        /// a scrolling detail pane's content grows.
        static let statCardMinWidth: CGFloat = 132
        static let statCardSpacing: CGFloat = 10
        static let statCardPadding: CGFloat = 12
        static let detailMaxWidth: CGFloat = 760
        /// Welcome cards sheet.
        static let onboardingSize = CGSize(width: 600, height: 500)
        /// Diameter and stroke of the sidebar swipe ring that creates a profile.
        static let swipeRing: CGFloat = 26
        static let swipeRingLine: CGFloat = 3
    }

    private static func dynamic(light: Int, dark: Int) -> NSColor {
        NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        }
    }
}

// MARK: - App icon

/// Draws the app icon: a desktop monitor showing Colima's stacked lime crates,
/// with a llama peeking over the top. The monitor says "desktop app"; the crates
/// and llama say "Colima".
enum AppIconArt {
    /// Icon at `size` points (square). Used for the Dock when run unbundled and by
    /// `scripts/make-icon.sh` to build `AppIcon.icns`.
    static func image(size: CGFloat = 1024) -> NSImage {
        NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.scaleBy(x: rect.width / 1024, y: rect.height / 1024)
            draw()
            return true
        }
    }

    /// Draws on a 1024×1024 canvas, origin bottom-left.
    private static func draw() {
        // Background tile (macOS icon grid: 824 pt body, 100 pt margin).
        let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
        shadow.shadowOffset = NSSize(width: 0, height: -10)
        shadow.shadowBlurRadius = 24
        shadow.set()
        NSColor.white.setFill()
        tile.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSGradient(starting: NSColor(white: 1, alpha: 1), ending: NSColor(srgbRed: 0.93, green: 0.94, blue: 0.90, alpha: 1))?
            .draw(in: tile, angle: -90)

        NSGraphicsContext.saveGraphicsState()
        tile.addClip()
        drawLlama()
        drawMonitor()
        NSGraphicsContext.restoreGraphicsState()
    }

    /// Llama head and neck rising behind the monitor's top-left corner, facing right.
    private static func drawLlama() {
        Brand.ink.setFill()
        // Neck (bottom hidden by the monitor), long enough to read as a llama.
        NSBezierPath(roundedRect: NSRect(x: 286, y: 620, width: 74, height: 230), xRadius: 37, yRadius: 37).fill()
        // Head: long, with a rounded muzzle.
        NSBezierPath(roundedRect: NSRect(x: 286, y: 792, width: 112, height: 70), xRadius: 35, yRadius: 35).fill()
        NSBezierPath(roundedRect: NSRect(x: 360, y: 786, width: 96, height: 56), xRadius: 28, yRadius: 28).fill()
        // Ears: banana-shaped, leaning back.
        for x in [CGFloat(294), CGFloat(330)] {
            let ear = NSBezierPath()
            ear.move(to: NSPoint(x: x, y: 846))
            ear.curve(to: NSPoint(x: x - 4, y: 912), controlPoint1: NSPoint(x: x - 12, y: 870),
                      controlPoint2: NSPoint(x: x - 14, y: 900))
            ear.curve(to: NSPoint(x: x + 26, y: 846), controlPoint1: NSPoint(x: x + 14, y: 908),
                      controlPoint2: NSPoint(x: x + 28, y: 876))
            ear.close()
            ear.fill()
        }
        // Eye.
        NSColor.white.setFill()
        NSBezierPath(ovalIn: NSRect(x: 360, y: 820, width: 20, height: 20)).fill()
    }

    private static func drawMonitor() {
        // Stand: neck and foot.
        Brand.ink.setFill()
        let neck = NSBezierPath()
        neck.move(to: NSPoint(x: 470, y: 300))
        neck.line(to: NSPoint(x: 554, y: 300))
        neck.line(to: NSPoint(x: 576, y: 220))
        neck.line(to: NSPoint(x: 448, y: 220))
        neck.close()
        neck.fill()
        NSBezierPath(roundedRect: NSRect(x: 352, y: 194, width: 320, height: 38), xRadius: 19, yRadius: 19).fill()

        // Bezel and screen.
        NSBezierPath(roundedRect: NSRect(x: 186, y: 292, width: 652, height: 452), xRadius: 46, yRadius: 46).fill()
        let screenRect = NSRect(x: 214, y: 330, width: 596, height: 386)
        let screen = NSBezierPath(roundedRect: screenRect, xRadius: 22, yRadius: 22)
        NSGradient(starting: NSColor(srgbRed: 0.17, green: 0.19, blue: 0.14, alpha: 1),
                   ending: NSColor(srgbRed: 0.10, green: 0.11, blue: 0.08, alpha: 1))?.draw(in: screen, angle: -90)

        // Colima's crates: two on the bottom, one on top.
        let s: CGFloat = 124, gap: CGFloat = 16
        let left = screenRect.midX - s - gap / 2
        let bottom: CGFloat = 374
        crate(at: NSPoint(x: left, y: bottom), size: s)
        crate(at: NSPoint(x: left + s + gap, y: bottom), size: s)
        crate(at: NSPoint(x: screenRect.midX - s / 2, y: bottom + s + gap), size: s)
    }

    private static func crate(at origin: NSPoint, size s: CGFloat) {
        let r = NSRect(origin: origin, size: NSSize(width: s, height: s))
        Brand.lime.setFill()
        NSBezierPath(roundedRect: r, xRadius: 14, yRadius: 14).fill()
        Brand.limeShade.setStroke()
        let inner = NSBezierPath(roundedRect: r.insetBy(dx: 24, dy: 24), xRadius: 6, yRadius: 6)
        inner.lineWidth = 9
        inner.stroke()
    }
}

// MARK: - Menu bar glyph

extension AppIconArt {
    /// Template menu bar glyph: a monitor holding three crates. Running fills all
    /// crates, starting/stopping fills the bottom row, other states show outlines.
    static func menuBarGlyph(for state: VMGlyphState) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 16), flipped: false) { _ in
            NSColor.black.set()
            let bezel = NSBezierPath(roundedRect: NSRect(x: 1, y: 4.25, width: 16, height: 11), xRadius: 2, yRadius: 2)
            bezel.lineWidth = 1.5
            bezel.stroke()
            // Stand.
            NSBezierPath(rect: NSRect(x: 8.25, y: 1.75, width: 1.5, height: 2.5)).fill()
            NSBezierPath(roundedRect: NSRect(x: 5.5, y: 0.5, width: 7, height: 1.5), xRadius: 0.75, yRadius: 0.75).fill()

            // Crates (3.2 pt squares) centered on the screen.
            let s: CGFloat = 3.2
            let boxes = [NSRect(x: 5.3, y: 6, width: s, height: s), NSRect(x: 9.5, y: 6, width: s, height: s),
                         NSRect(x: 7.4, y: 10, width: s, height: s)]
            for (i, box) in boxes.enumerated() {
                let filled = state == .running || (state == .busy && i < 2)
                if filled {
                    NSBezierPath(rect: box).fill()
                } else {
                    let p = NSBezierPath(rect: box.insetBy(dx: 0.5, dy: 0.5))
                    p.lineWidth = 1
                    p.stroke()
                }
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    enum VMGlyphState { case running, busy, idle }
}
