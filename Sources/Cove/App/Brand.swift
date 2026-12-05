import AppKit
import SwiftUI

/// Colima brand colors and Cove's icon art.
///
/// Colima's logo is black line art with lime-green container crates (#B6D446).
/// Cove uses that lime as its accent, darkened where white text sits on it.
enum Brand {
    /// Colima logo lime. Art and status dots on dark backgrounds.
    static let lime = NSColor(srgbRed: 0xB6 / 255, green: 0xD4 / 255, blue: 0x46 / 255, alpha: 1)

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
    /// Container status dots: the theme lime (same as `running`) for running, amber for paused
    /// or restarting. Stopped dots stay a hollow `icon` ring.
    static let statusRunning = running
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
        /// "+" tile on the New Profile page revealed by swiping past the last profile.
        static let newProfileTile: CGFloat = 52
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

/// Draws the app icon: a lime cove (a thick arc open to the right, like a bay) holding a
/// shipping container, on a dark olive tile. Same shapes as the Icon Composer layers in
/// `Resources/Icon/Cove.icon`, which give the Dock its Default, Dark, Clear and Tinted looks;
/// this flat copy is for the onboarding screen, the Dock when run unbundled, and the .icns
/// fallback that `scripts/make-icon.sh` renders.
enum AppIconArt {
    /// Icon at `size` points (square).
    static func image(size: CGFloat = 1024) -> NSImage {
        NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.scaleBy(x: rect.width / 1024, y: rect.height / 1024)
            draw()
            return true
        }
    }

    /// Draws on a 1024×1024 canvas, origin bottom-left. The tile follows the macOS icon grid
    /// (824 pt body, 100 pt margin) with no baked-in shadow; the system adds its own.
    private static func draw() {
        let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
        NSGradient(starting: NSColor(srgbRed: 0.137, green: 0.153, blue: 0.102, alpha: 1),
                   ending: NSColor(srgbRed: 0.071, green: 0.078, blue: 0.051, alpha: 1))?.draw(in: tile, angle: -90)

        // The glyph is drawn on the full 1024 canvas, like the Icon Composer layers, then
        // scaled into the tile.
        NSGraphicsContext.saveGraphicsState()
        let t = NSAffineTransform()
        t.translateX(by: 100, yBy: 100)
        t.scale(by: 824 / 1024)
        t.concat()
        drawCove()
        drawContainer()
        NSGraphicsContext.restoreGraphicsState()
    }

    /// Thick arc around the centre, open 80° to the right, round ends.
    private static func drawCove() {
        let arc = NSBezierPath()
        arc.appendArc(withCenter: NSPoint(x: 512, y: 512), radius: 250, startAngle: 40, endAngle: 320, clockwise: false)
        arc.lineWidth = 120
        arc.lineCapStyle = .round
        Brand.lime.setStroke()
        arc.stroke()
    }

    /// A shipping container seen from the side, with four ribs cut out.
    private static func drawContainer() {
        let body = NSBezierPath(roundedRect: NSRect(x: 402, y: 442, width: 220, height: 140), xRadius: 26, yRadius: 26)
        for x in [CGFloat(439), 483, 527, 571] {
            body.append(NSBezierPath(rect: NSRect(x: x, y: 470, width: 14, height: 84)))
        }
        body.windingRule = .evenOdd
        NSColor(srgbRed: 0xD6 / 255, green: 0xEE / 255, blue: 0x7A / 255, alpha: 1).setFill()
        body.fill()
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
