#!/usr/bin/env bash
# Render Cove's flat app icon (drawn in Sources/Cove/App/Brand.swift) to an .icns file.
# bundle.sh uses this only when Xcode's actool is missing; normally the icon comes from
# Resources/Icon/Cove.icon, which also has the Dark, Clear and Tinted looks.
# Usage: scripts/make-icon.sh <out.icns>
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="$1"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cat > "$WORK/main.swift" <<'SWIFT'
import AppKit
let dir = CommandLine.arguments[1]
for (pt, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
    let px = pt * scale
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    AppIconArt.image().draw(in: NSRect(x: 0, y: 0, width: px, height: px))
    NSGraphicsContext.restoreGraphicsState()
    let name = scale == 1 ? "icon_\(pt)x\(pt).png" : "icon_\(pt)x\(pt)@2x.png"
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(dir)/\(name)"))
}
SWIFT
swiftc -o "$WORK/render" Sources/Cove/App/Brand.swift "$WORK/main.swift"
mkdir -p "$WORK/AppIcon.iconset"
"$WORK/render" "$WORK/AppIcon.iconset"
iconutil -c icns -o "$OUT" "$WORK/AppIcon.iconset"
