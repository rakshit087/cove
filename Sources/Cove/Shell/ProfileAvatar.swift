import SwiftUI
import CoveKit

/// How a profile's llama shows its VM state: full colour when running, grey and faded when
/// stopped, a slow pulse while starting or stopping, a small warning badge when stuck.
enum ProfileAvatarStatus: Equatable {
    case running, stopped, busy, stuck

    var label: String {
        switch self {
        case .running: "Running"
        case .stopped: "Stopped"
        case .busy: "Busy"
        case .stuck: "Stuck"
        }
    }
}

extension AppModel {
    /// The selected profile follows `vmState`; the others only know running or not.
    func avatarStatus(for name: String) -> ProfileAvatarStatus {
        if name == selectedProfile {
            switch vmState {
            case .running: return .running
            case .starting, .stopping: return .busy
            case .stuck: return .stuck
            default: return .stopped
            }
        }
        return profiles.first { $0.name == name }?.isRunning == true ? .running : .stopped
    }
}

/// A profile's llama: the app icon's silhouette with the profile's own gradient and wool
/// pattern (see `ProfileAvatarStyle`). `size` is the height; the llama is narrower than tall.
struct ProfileAvatar: View {
    let name: String
    var status: ProfileAvatarStatus = .running
    var size: CGFloat = 16
    /// Off for still images (menus, the toolbar), which cannot animate.
    var animated = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static func width(forHeight h: CGFloat) -> CGFloat { (h * LlamaShape.aspect).rounded(.up) }

    var body: some View {
        art
            .frame(width: Self.width(forHeight: size), height: size)
            .overlay(alignment: .bottomTrailing) {
                if status == .stuck {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .symbolRenderingMode(.multicolor)
                        .font(.system(size: max(7, size * 0.48), weight: .bold))
                        .offset(x: size * 0.18, y: size * 0.04)
                }
            }
            .help("\(ColimaProfile.displayName(for: name)) — \(status.label)")
            .accessibilityElement()
            .accessibilityLabel("\(ColimaProfile.displayName(for: name)) — \(status.label)")
    }

    @ViewBuilder private var art: some View {
        // Grey is drawn, not filtered: `saturation` is lost when rendered to a menu image.
        let base = LlamaArt(style: .forProfile(name), grey: status == .stopped)
            .opacity(status == .stopped ? 0.6 : 1)
        if status == .busy, animated, !reduceMotion {
            base.phaseAnimator([1.0, 0.4]) { v, o in v.opacity(o) } animation: { _ in .easeInOut(duration: 0.9) }
        } else {
            base.opacity(status == .busy ? 0.6 : 1)
        }
    }
}

/// The llama filled with its gradient, the wool pattern drawn tone-on-tone inside it.
struct LlamaArt: View {
    let style: ProfileAvatarStyle
    var grey = false

    var body: some View {
        Canvas { ctx, size in
            let rect = CGRect(origin: .zero, size: size)
            let shape = LlamaShape().path(in: rect)
            ctx.clip(to: shape, style: FillStyle(eoFill: true))
            let b = shape.boundingRect
            let light = grey ? Color(white: 0.78) : Color(hex: style.palette.light)
            let deep = grey ? Color(white: 0.45) : Color(hex: style.palette.deep)
            ctx.fill(Path(b), with: .linearGradient(
                Gradient(colors: [light, deep]),
                startPoint: CGPoint(x: b.minX + b.width * 0.8, y: b.minY),
                endPoint: CGPoint(x: b.minX + b.width * 0.2, y: b.maxY)))
            Self.drawPattern(style.pattern, in: &ctx, bounds: b, height: size.height)
        }
    }

    /// Thin white marks at low opacity: visible as texture, never louder than the silhouette.
    private static func drawPattern(_ pattern: ProfileAvatarStyle.Pattern, in ctx: inout GraphicsContext,
                                    bounds b: CGRect, height h: CGFloat) {
        let p = max(3, h * 0.16)                    // period
        let line = max(0.6, h * 0.035)
        let ink = GraphicsContext.Shading.color(.white.opacity(0.28))
        var path = Path()
        switch pattern {
        case .stripes:
            var x = b.minX - b.height
            while x < b.maxX {
                path.move(to: CGPoint(x: x, y: b.maxY)); path.addLine(to: CGPoint(x: x + b.height, y: b.minY))
                x += p
            }
            ctx.stroke(path, with: ink, lineWidth: line)
        case .dots:
            var row = 0
            for y in stride(from: b.minY, through: b.maxY, by: p) {
                let shift = row.isMultiple(of: 2) ? 0 : p / 2
                for x in stride(from: b.minX + shift, through: b.maxX, by: p) {
                    let r = p * 0.17
                    path.addEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
                }
                row += 1
            }
            ctx.fill(path, with: ink)
        case .chevrons:
            for y in stride(from: b.minY, through: b.maxY + p, by: p) {
                path.move(to: CGPoint(x: b.minX, y: y))
                var x = b.minX, up = true
                while x < b.maxX {
                    x += p / 2
                    path.addLine(to: CGPoint(x: x, y: y + (up ? -p * 0.3 : 0)))
                    up.toggle()
                }
            }
            ctx.stroke(path, with: ink, lineWidth: line)
        case .checks:
            let s = p * 0.75
            var row = 0
            for y in stride(from: b.minY, through: b.maxY, by: s) {
                var col = row % 2
                for x in stride(from: b.minX, through: b.maxX, by: s) {
                    if col.isMultiple(of: 2) { path.addRect(CGRect(x: x, y: y, width: s, height: s)) }
                    col += 1
                }
                row += 1
            }
            ctx.fill(path, with: .color(.white.opacity(0.16)))
        case .waves:
            for y in stride(from: b.minY, through: b.maxY + p, by: p) {
                path.move(to: CGPoint(x: b.minX, y: y))
                for x in stride(from: b.minX, through: b.maxX, by: 0.5) {
                    path.addLine(to: CGPoint(x: x, y: y + sin((x - b.minX) / p * 2 * .pi) * p * 0.22))
                }
            }
            ctx.stroke(path, with: ink, lineWidth: line)
        case .curls:
            var row = 0
            for y in stride(from: b.minY, through: b.maxY, by: p * 0.8) {
                let shift = row.isMultiple(of: 2) ? 0 : p / 2
                for x in stride(from: b.minX + shift, through: b.maxX, by: p) {
                    path.addArc(center: CGPoint(x: x, y: y), radius: p * 0.3,
                                startAngle: .degrees(200), endAngle: .degrees(520), clockwise: false)
                    path.closeSubpath()
                }
                row += 1
            }
            ctx.stroke(path, with: ink, lineWidth: line)
        }
    }
}

/// The app icon's llama (same curves as `llama.svg` and `AppIconArt.drawLlama`), fitted to the
/// rect. Fill it with the even-odd rule so the eye is cut out.
struct LlamaShape: Shape {
    /// The silhouette's box in the 1024 artboard, and its width / height.
    static let box = CGRect(x: 226, y: 104, width: 598, height: 920)
    static let aspect = box.width / box.height

    func path(in rect: CGRect) -> Path {
        let s = min(rect.width / Self.box.width, rect.height / Self.box.height)
        let ox = rect.midX - Self.box.midX * s, oy = rect.midY - Self.box.midY * s
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: ox + x * s, y: oy + y * s) }
        var p = Path()
        func c(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat, _ x: CGFloat, _ y: CGFloat) {
            p.addCurve(to: pt(x, y), control1: pt(x1, y1), control2: pt(x2, y2))
        }
        p.move(to: pt(230, 1024))
        c(255, 870, 320, 720, 330, 580)    // back of the neck
        c(335, 470, 345, 390, 392, 318)    // back of the head
        c(372, 240, 368, 160, 402, 112)    // first ear
        c(438, 146, 458, 214, 468, 268)
        c(480, 236, 502, 158, 546, 108)    // second ear
        c(576, 158, 578, 226, 570, 282)
        c(600, 258, 642, 266, 650, 300)    // wool tuft
        c(684, 294, 716, 318, 710, 350)
        c(764, 362, 816, 394, 818, 442)    // snout
        c(822, 490, 780, 514, 720, 514)
        c(660, 514, 612, 532, 594, 592)    // chin and throat
        c(582, 700, 640, 880, 720, 1024)   // front of the neck
        p.closeSubpath()
        p.addEllipse(in: CGRect(origin: pt(537, 360), size: CGSize(width: 76 * s, height: 76 * s)))  // eye
        return p
    }
}

/// Still avatars for places that take an image (menu items, the toolbar menu label).
/// Cached: menus rebuild their items often.
@MainActor
enum ProfileAvatarImage {
    private static var cache: [String: NSImage] = [:]

    static func make(_ name: String, status: ProfileAvatarStatus, height: CGFloat = 16,
                     trailing: CGFloat = 0) -> NSImage {
        let key = "\(name)|\(status)|\(height)|\(trailing)"
        if let hit = cache[key] { return hit }
        let renderer = ImageRenderer(content:
            ProfileAvatar(name: name, status: status, size: height, animated: false)
                .padding(.trailing, trailing)
                .padding(.trailing, status == .stuck ? height * 0.2 : 0))
        renderer.scale = 2
        let image = renderer.nsImage ?? NSImage(size: NSSize(width: height, height: height))
        image.isTemplate = false
        cache[key] = image
        return image
    }
}

extension Color {
    /// 0xRRGGBB in sRGB.
    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

#Preview {
    HStack(spacing: 16) {
        ForEach(["default", "dev", "work", "k8s", "test"], id: \.self) { ProfileAvatar(name: $0, size: 48) }
    }
    .padding()
}

/// Dev aid: COVE_AVATAR_SHEET=<file.png> writes a sheet of sample llamas (every state, a few
/// sizes, on dark and light) and quits.
@MainActor
enum ProfileAvatarSheet {
    static func writeIfRequested() {
        guard let out = ProcessInfo.processInfo.environment["COVE_AVATAR_SHEET"], !out.isEmpty else { return }
        let names = ["default", "dev", "work", "k8s", "test", "staging", "ml", "web", "rakshit", "arm64"]
        let sheet = HStack(spacing: 0) {
            ForEach([ColorScheme.dark, .light], id: \.self) { scheme in
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 14) {
                        Text("menu bar").frame(width: 70, alignment: .leading)
                        ForEach([MenuBarGlyph.State.running, .busy, .idle], id: \.self) { g in
                            Image(nsImage: MenuBarGlyph.image(g)).renderingMode(.template)
                            Image(nsImage: MenuBarGlyph.image(g)).renderingMode(.template)
                                .resizable().interpolation(.high).frame(width: 54, height: 54)
                        }
                    }
                    ForEach(names, id: \.self) { n in
                        HStack(spacing: 14) {
                            Text(n).frame(width: 70, alignment: .leading)
                            ProfileAvatar(name: n, size: 64, animated: false)
                            ProfileAvatar(name: n, size: 32, animated: false)
                            ProfileAvatar(name: n, size: 18, animated: false)
                            ProfileAvatar(name: n, size: 16, animated: false)
                            ProfileAvatar(name: n, status: .stopped, size: 18, animated: false)
                            ProfileAvatar(name: n, status: .busy, size: 18, animated: false)
                            ProfileAvatar(name: n, status: .stuck, size: 18, animated: false)
                            Text(ProfileAvatarStyle.forProfile(n).palette.name + " · "
                                 + String(describing: ProfileAvatarStyle.forProfile(n).pattern))
                                .font(.caption).foregroundStyle(.secondary)
                                .frame(width: 120, alignment: .leading)
                        }
                    }
                }
                .padding(20)
                .background(scheme == .dark ? Color(white: 0.13) : Color(white: 0.97))
                .environment(\.colorScheme, scheme)
                .foregroundStyle(scheme == .dark ? .white : .black)
            }
        }
        let r = ImageRenderer(content: sheet)
        r.scale = 2
        if let cg = r.cgImage {
            try? NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])?
                .write(to: URL(fileURLWithPath: out))
        }
        exit(0)
    }
}
