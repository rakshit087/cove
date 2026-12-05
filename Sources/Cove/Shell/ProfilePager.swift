import SwiftUI
import AppKit
import CoveKit

/// Arc-style Spaces paging for Colima profiles. A two-finger horizontal swipe on the sidebar
/// drags the content with the fingers, then snaps to the previous / next profile. At the first
/// profile the content stretches a little and springs back.
///
/// Swiping left past the last profile (fingers right to left) slides the sidebar away 1:1 and
/// brings in a "New Profile" page from the right edge: a "+" tile that grows as you pull. Past
/// the commit point the tile snaps to lime with a trackpad tick (and ticks again if you pull
/// back). Letting go there slides the page in and opens the New Profile sheet; letting go
/// earlier springs back. With Reduce Motion the page fades in over the sidebar instead.
private struct ProfilePager: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// How far the swipe has pulled toward the New Profile page (points, 0 when not revealing).
    @State private var pull: CGFloat = 0
    /// Past the commit point: letting go opens the New Profile sheet.
    @State private var armed = false
    @State private var offset: CGFloat = 0
    @State private var width: CGFloat = 220
    @State private var accumulated: CGFloat = 0
    @State private var monitor: Any?
    @State private var frameInWindow: CGRect = .zero
    @State private var dragging = false
    @State private var claimed = false

    /// Pull needed to commit, as a share of the sidebar width.
    private var commitDistance: CGFloat { max(width * 0.4, 80) }
    private var progress: Double { Double(min(pull / commitDistance, 1)) }

    func body(content: Content) -> some View {
        content
            .offset(x: offset)
            // Fade only while paging between profiles; the New Profile reveal slides, Arc-like.
            .opacity(pull > 0 ? 1 : 1 - min(abs(offset) / max(width, 1), 1) * 0.5)
            // The page fills the strip the content has uncovered at the right edge, so the tile
            // stays centred in view as it slides in; with Reduce Motion it covers the sidebar.
            .overlay(alignment: .trailing) {
                if pull > 0 || armed {
                    NewProfilePage(progress: progress, armed: armed, reduceMotion: reduceMotion)
                        .frame(width: reduceMotion ? width : max(-offset, 0))
                        .opacity(reduceMotion ? progress : 1)
                        .allowsHitTesting(false)
                }
            }
            .clipped()
            .background {
                GeometryReader { geo in
                    Color.clear
                        .onAppear { width = geo.size.width; frameInWindow = geo.frame(in: .global); peekForScreenshots() }
                        .onChange(of: geo.size.width) { _, w in width = w }
                        .onChange(of: geo.frame(in: .global)) { _, f in frameInWindow = f }
                }
            }
            .onAppear(perform: install)
            .onDisappear(perform: uninstall)
    }

    /// Dev aid: COVE_PROFILE_PEEK=0.6 (or 1 for the committed state) holds the New Profile page
    /// at that much of the commit distance, for screenshots.
    private func peekForScreenshots() {
        guard let v = ProcessInfo.processInfo.environment["COVE_PROFILE_PEEK"], let f = Double(v), f > 0 else { return }
        pull = commitDistance * CGFloat(f)
        armed = pull >= commitDistance
        offset = reduceMotion ? 0 : -revealOffset(pull)
    }

    private func install() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
            handle(event) ? nil : event
        }
    }

    private func uninstall() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    /// Returns true when the event is consumed (a horizontal swipe over the sidebar).
    private func handle(_ event: NSEvent) -> Bool {
        guard let window = event.window, window.isKeyWindow else { return false }
        // Window coordinates are bottom-left; the global SwiftUI frame is top-left of the content view.
        let p = event.locationInWindow
        let h = window.contentView?.bounds.height ?? 0
        let point = CGPoint(x: p.x, y: h - p.y)

        switch event.phase {
        case .began:
            accumulated = 0
            dragging = frameInWindow.contains(point)
        case .changed, .ended, .cancelled:
            break
        default:
            // Momentum events: swallow while we own the gesture.
            return dragging && event.momentumPhase != []
        }
        guard dragging else { return false }

        if event.phase == .changed {
            // Only claim the gesture when it is clearly horizontal (vertical scroll stays with the list).
            if !claimed {
                if abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) { claimed = true } else { return false }
            }
            accumulated += event.scrollingDeltaX
            track(accumulated)
            return true
        }
        let wasClaimed = claimed
        dragging = false; claimed = false
        guard wasClaimed else { return false }
        finish(translation: accumulated)
        accumulated = 0
        return true
    }

    private var hasPrev: Bool { model.selectedProfileIndex > 0 }
    private var hasNext: Bool { model.selectedProfileIndex < model.profileNames.count - 1 }
    private var canCreateProfile: Bool { !hasNext && !model.vmState.isBusy && model.vmState != .notInstalled }

    /// Follows the fingers: toward a neighbour 1:1; left past the last profile reveals the New
    /// Profile page; anything else stretches a little.
    private func track(_ t: CGFloat) {
        if t < 0 && !hasNext && canCreateProfile {
            pull = -t
            offset = reduceMotion ? 0 : -revealOffset(pull)
            let nowArmed = pull >= commitDistance
            if nowArmed != armed {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                armed = nowArmed
            }
            return
        }
        pull = 0; armed = false
        if reduceMotion { offset = 0; return }
        if (t > 0 && !hasPrev) || (t < 0 && !hasNext) {
            let limit: CGFloat = 36
            offset = (t < 0 ? -1 : 1) * limit * (1 - exp(-abs(t) / 120))
        } else {
            offset = t
        }
    }

    /// 1:1 up to the full sidebar width, damped beyond it.
    private func revealOffset(_ r: CGFloat) -> CGFloat {
        r <= width ? r : width + 40 * (1 - exp(-(r - width) / 120))
    }

    private func springBack() {
        withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.35, dampingFraction: 0.8)) {
            offset = 0; pull = 0; armed = false
        }
    }

    private func finish(translation t: CGFloat) {
        if armed {
            // Slide the page fully in, then open the sheet and put the sidebar back underneath it.
            let land = {
                model.showNewProfile = true
                offset = 0; pull = 0; armed = false
            }
            if reduceMotion { land(); return }
            withAnimation(.spring(response: 0.3, dampingFraction: 0.9)) { offset = -width } completion: { land() }
            return
        }
        if pull > 0 { springBack(); return }
        let threshold = width * 0.28
        let step = t > threshold ? -1 : (t < -threshold ? 1 : 0)
        guard step != 0, model.selectAdjacentProfile(step) else { springBack(); return }
        if reduceMotion { offset = 0; return }
        // Slide the old content off, drop the new one in from the opposite side.
        let out: CGFloat = step > 0 ? -width : width
        withAnimation(.easeIn(duration: 0.12)) { offset = out } completion: {
            offset = -out
            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { offset = 0 }
        }
    }
}

extension View {
    /// Two-finger swipe paging between Colima profiles (Arc "Spaces" style).
    func profilePager() -> some View { modifier(ProfilePager()) }
}

/// The page that slides in from the right when swiping past the last profile: a "+" tile that
/// grows with the pull and turns lime once letting go would open the New Profile sheet.
struct NewProfilePage: View {
    let progress: Double
    let armed: Bool
    var reduceMotion = false

    var body: some View {
        let tile = Brand.Metrics.newProfileTile
        VStack(spacing: 10) {
            Image(systemName: "plus")
                .font(.system(size: tile * 0.42, weight: .semibold))
                .foregroundStyle(armed ? AnyShapeStyle(Brand.selectionText) : AnyShapeStyle(.secondary))
                .frame(width: tile, height: tile)
                .background(RoundedRectangle(cornerRadius: tile * 0.28, style: .continuous)
                    .fill(armed ? AnyShapeStyle(Brand.selection.opacity(0.22)) : AnyShapeStyle(Brand.iconTile)))
                .overlay(RoundedRectangle(cornerRadius: tile * 0.28, style: .continuous)
                    .strokeBorder(Brand.selection.opacity(armed ? 0.8 : 0), lineWidth: 1.5))
                .scaleEffect(armed || reduceMotion ? 1 : 0.6 + 0.3 * progress)
                .opacity(armed ? 1 : 0.35 + 0.65 * progress)
            // The label shows once the revealed strip is wide enough for it; until then an
            // empty slot of the same height keeps the tile from jumping.
            ViewThatFits(in: .horizontal) {
                label
                label.hidden().frame(width: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(reduceMotion ? AnyShapeStyle(.background) : AnyShapeStyle(.clear))
        .animation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.6), value: armed)
        .accessibilityHidden(true)
    }

    private var label: some View {
        Text("New Profile")
            .font(.callout.weight(armed ? .semibold : .regular))
            .foregroundStyle(armed ? AnyShapeStyle(Brand.selectionText) : AnyShapeStyle(.secondary))
            .opacity(min(progress * 1.5, 1))
            .lineLimit(1).fixedSize()
    }
}

/// One dot per profile at the bottom of the sidebar. The selected one is a wider capsule;
/// colour shows whether the VM is running. Click to switch.
struct ProfileDots: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let names = model.profileNames
        if names.count > 1 {
            HStack(spacing: 8) {
                ForEach(Array(names.enumerated()), id: \.element) { index, name in
                    let selected = name == model.selectedProfile
                    Button { withAnimation(.snappy) { _ = model.selectProfile(at: index) } } label: {
                        Capsule()
                            .fill(color(for: name).opacity(selected ? 1 : 0.45))
                            .frame(width: selected ? 18 : 8, height: 8)
                            .frame(minHeight: 16)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(ColimaProfile.displayName(for: name))
                    .accessibilityLabel("Profile \(ColimaProfile.displayName(for: name))")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func color(for name: String) -> Color {
        model.profiles.first { $0.name == name }?.isRunning == true ? Brand.running : .gray
    }
}
