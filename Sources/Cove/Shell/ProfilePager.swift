import SwiftUI
import AppKit
import CoveKit
import os

/// COVE_DEBUG_SWIPE=1 logs every scroll event the pager sees (subsystem app.cove, category swipe).
private let swipeLog: Logger? = ProcessInfo.processInfo.environment["COVE_DEBUG_SWIPE"] == "1"
    ? Logger(subsystem: "app.cove", category: "swipe") : nil

/// Arc-style Spaces paging for Colima profiles. A two-finger horizontal swipe on the sidebar
/// drags the content with the fingers, then snaps to the previous / next profile. At the first
/// profile the content stretches a little and springs back.
///
/// Swiping left past the last profile (fingers right to left) slides the sidebar away 1:1 and
/// brings in a "New Profile" page from the right edge: a colourless "+" tile whose lime border
/// draws itself around as you pull, with a trackpad tick every eighth of the way. When the border
/// closes (the commit point) the tile fills with lime and a stronger double pulse plays; pulling
/// back un-fills it with one tick. Letting go there slides the page in and opens the New Profile
/// sheet; letting go earlier springs back. With Reduce Motion the page fades in over the sidebar
/// and the stages cross-fade.
private struct ProfilePager: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// How far the swipe has pulled toward the New Profile page (points, 0 when not revealing).
    @State private var pull: CGFloat = 0
    /// Past the commit point: letting go opens the New Profile sheet.
    @State private var armed = false
    @State private var offset: CGFloat = 0
    @State private var width: CGFloat = 220
    @State private var monitor: Any?
    /// Bookkeeping for the gesture in progress. A plain object, so updating it on every scroll
    /// event does not make SwiftUI redraw the sidebar; only `offset`, `pull` and `armed` do.
    @State private var tracking = SwipeTracking()

    /// Pull needed to commit, as a share of the sidebar width.
    private var commitDistance: CGFloat { max(width * 0.6, 110) }
    private var progress: Double { Double(min(pull / commitDistance, 1)) }

    func body(content: Content) -> some View {
        content
            // Offset only: fading the glass sidebar made it re-render and flash at both ends.
            .offset(x: offset)
            // The page fills the strip the content has uncovered at the right edge, so the tile
            // stays centred in view as it slides in; with Reduce Motion it covers the sidebar.
            .overlay(alignment: .trailing) {
                // Always mounted (hidden at rest), so it is not rebuilt as each swipe starts.
                NewProfilePage(progress: progress, armed: armed, reduceMotion: reduceMotion)
                    .frame(width: reduceMotion ? width : max(-offset, 0))
                    .opacity(reduceMotion ? progress : (pull > 0 || armed ? 1 : 0))
                    .allowsHitTesting(false)
            }
            .clipped()
            .background {
                GeometryReader { geo in
                    Color.clear
                        .onAppear { width = geo.size.width; tracking.frameInWindow = geo.frame(in: .global); peekForScreenshots() }
                        .onChange(of: geo.size.width) { _, w in width = w }
                        .onChange(of: geo.frame(in: .global)) { _, f in tracking.frameInWindow = f }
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
    ///
    /// The sidebar's scroll view takes over the whole gesture once it sees its start, so the
    /// start (may-begin / began) is held back here. The first movement decides: horizontal
    /// swipes are ours; vertical ones get the held start replayed to the list and pass through.
    private func handle(_ event: NSEvent) -> Bool {
        guard let window = event.window, window.isKeyWindow else { return false }
        // Window coordinates are bottom-left; the global SwiftUI frame is top-left of the content view.
        let p = event.locationInWindow
        let h = window.contentView?.bounds.height ?? 0
        let point = CGPoint(x: p.x, y: h - p.y)
        swipeLog?.info("phase=\(event.phase.rawValue, privacy: .public) mom=\(event.momentumPhase.rawValue, privacy: .public) dx=\(event.scrollingDeltaX, privacy: .public) dy=\(event.scrollingDeltaY, privacy: .public) gesture=\(String(describing: tracking.gesture), privacy: .public) pull=\(pull, privacy: .public)")

        // Momentum after a swipe we own: swallow it so the list does not scroll on.
        if event.phase == [] {
            return event.momentumPhase != [] && tracking.gesture == .claimed
        }
        switch event.phase {
        case .mayBegin, .began:
            if event.phase == .mayBegin || tracking.gesture == nil || tracking.gesture == .passing {
                guard tracking.frameInWindow.contains(point), event.hasPreciseScrollingDeltas else { tracking.gesture = nil; return false }
                tracking.gesture = .undecided
                tracking.accumulated = 0
                tracking.heldStart.append(event)
                return true
            }
            tracking.heldStart.append(event)
            return true
        case .changed:
            switch tracking.gesture {
            case .undecided?:
                let dx = abs(event.scrollingDeltaX), dy = abs(event.scrollingDeltaY)
                if dx == 0 && dy == 0 { return true }
                if dx > dy {
                    tracking.gesture = .claimed
                    tracking.heldStart.removeAll()
                } else {
                    // Vertical: give the list the start it missed, then let the gesture through.
                    tracking.gesture = .passing
                    for e in tracking.heldStart { window.sendEvent(e) }
                    tracking.heldStart.removeAll()
                    return false
                }
            case .claimed?: break
            default: return false
            }
            tracking.accumulated += event.scrollingDeltaX
            track(tracking.accumulated)
            return true
        default: // ended, cancelled
            let was = tracking.gesture
            tracking.gesture = nil
            tracking.heldStart.removeAll()
            switch was {
            case .claimed?:
                finish(translation: tracking.accumulated)
                tracking.accumulated = 0
                // Keep swallowing the momentum that follows this swipe.
                tracking.gesture = .claimed
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { if tracking.gesture == .claimed { tracking.gesture = nil } }
                return true
            case .undecided?: return true
            default: return false
            }
        }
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
            playHaptics(nowArmed: nowArmed)
            armed = nowArmed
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

    /// The border is drawn in this many steps; each one ticks as it is reached.
    private static let borderSteps = 8

    /// A tick each time the border passes a new eighth (once per step until you pull back below
    /// it), a firm double pulse when it closes and the tile fills, one tick when it un-fills.
    private func playHaptics(nowArmed: Bool) {
        let performer = NSHapticFeedbackManager.defaultPerformer
        if nowArmed && !armed {
            tracking.tickedStep = Self.borderSteps
            performer.perform(.levelChange, performanceTime: .now)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                performer.perform(.generic, performanceTime: .now)
            }
            return
        }
        if !nowArmed && armed {
            performer.perform(.alignment, performanceTime: .now)
        }
        let step = min(Int(progress * Double(Self.borderSteps)), Self.borderSteps - 1)
        if step > tracking.tickedStep {
            performer.perform(.alignment, performanceTime: .now)
        }
        tracking.tickedStep = step
    }

    /// 1:1 up to the full sidebar width, damped beyond it.
    private func revealOffset(_ r: CGFloat) -> CGFloat {
        r <= width ? r : width + 40 * (1 - exp(-(r - width) / 120))
    }

    private func springBack() {
        withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.35, dampingFraction: 0.8)) {
            offset = 0; pull = 0; armed = false
        }
        tracking.tickedStep = 0
    }

    private func finish(translation t: CGFloat) {
        if armed {
            // Open the sheet and let the sidebar spring back underneath it in the same moment.
            model.showNewProfile = true
            springBack()
            return
        }
        if pull > 0 { springBack(); return }
        let threshold = width * 0.28
        let step = t > threshold ? -1 : (t < -threshold ? 1 : 0)
        guard step != 0, step > 0 ? hasNext : hasPrev else { springBack(); return }
        if reduceMotion { model.selectAdjacentProfile(step); offset = 0; return }
        // Slide the old content off, switch while it is out of view, then drop the new one in
        // from the opposite side.
        let out: CGFloat = step > 0 ? -width : width
        withAnimation(.easeIn(duration: 0.12)) { offset = out } completion: {
            model.selectAdjacentProfile(step)
            offset = -out
            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { offset = 0 }
        }
    }
}

private enum SwipeGesture { case undecided, claimed, passing }

private final class SwipeTracking {
    var accumulated: CGFloat = 0
    /// Where the current trackpad gesture over the sidebar stands; nil when there is none.
    var gesture: SwipeGesture?
    /// The gesture's start, held back until its first movement shows which way it goes.
    var heldStart: [NSEvent] = []
    /// Last border step (0…borderSteps) that played a tick, so each step ticks once per pass.
    var tickedStep = 0
    /// The sidebar's frame in window coordinates (top-left origin).
    var frameInWindow: CGRect = .zero
}

extension View {
    /// Two-finger swipe paging between Colima profiles (Arc "Spaces" style).
    func profilePager() -> some View { modifier(ProfilePager()) }
}

/// The page that slides in from the right when swiping past the last profile. The "+" tile
/// starts colourless; a lime border draws clockwise from the top centre as `progress` goes
/// 0 → 1, and once it closes (`armed`) the tile fills with lime and the "+" turns dark.
struct NewProfilePage: View {
    let progress: Double
    let armed: Bool
    var reduceMotion = false

    var body: some View {
        let tile = Brand.Metrics.newProfileTile
        let shape = TileOutline(cornerRadius: tile * 0.28)
        let line: CGFloat = 2.5
        VStack(spacing: 10) {
            Image(systemName: "plus")
                .font(.system(size: tile * 0.42, weight: .semibold))
                .foregroundStyle(armed ? AnyShapeStyle(Color.black.opacity(0.82)) : AnyShapeStyle(.secondary))
                .frame(width: tile, height: tile)
                // The fill springs in when the border closes.
                .background(shape.fill(Brand.selection)
                    .scaleEffect(armed || reduceMotion ? 1 : 0.4)
                    .opacity(armed ? 1 : 0))
                // A faint neutral outline, so the tile is there before any colour.
                .overlay(shape.inset(by: line / 2).stroke(.secondary.opacity(0.35), lineWidth: 1))
                // The lime border, drawn as far as the pull has gone (faded in with Reduce Motion).
                .overlay(shape.inset(by: line / 2)
                    .trim(from: 0, to: reduceMotion ? 1 : progress)
                    .stroke(Brand.selection, style: StrokeStyle(lineWidth: line, lineCap: .round))
                    .opacity(reduceMotion ? progress : 1))
                .scaleEffect(reduceMotion ? 1 : 0.85 + 0.15 * progress)
            // The label shows once the revealed strip is wide enough for it; until then an
            // empty slot of the same height keeps the tile from jumping.
            ViewThatFits(in: .horizontal) {
                label
                label.hidden().frame(width: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(reduceMotion ? AnyShapeStyle(.background) : AnyShapeStyle(.clear))
        .animation(reduceMotion ? .easeInOut(duration: 0.15) : .spring(response: 0.22, dampingFraction: 0.65), value: armed)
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

/// A rounded rectangle whose path starts at the top centre and runs clockwise, so trimming it
/// draws the border around from the top like a progress ring.
struct TileOutline: InsettableShape {
    var cornerRadius: CGFloat
    var insetAmount: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
        let c = max(min(cornerRadius - insetAmount, r.width / 2, r.height / 2), 0)
        var p = Path()
        p.move(to: CGPoint(x: r.midX, y: r.minY))
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.maxY), radius: c)
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: r.maxY), radius: c)
        p.addArc(tangent1End: CGPoint(x: r.minX, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: r.minY), radius: c)
        p.addArc(tangent1End: CGPoint(x: r.minX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.minY), radius: c)
        p.closeSubpath()
        return p
    }

    func inset(by amount: CGFloat) -> TileOutline {
        var s = self; s.insetAmount += amount; return s
    }
}

/// One dot per profile at the bottom of the sidebar. The selected one is a wider capsule;
/// colour shows whether the VM is running. Click to switch.
struct ProfileDots: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let names = model.profileNames
        if names.count > 1 {
            HStack(spacing: 8) {
                ForEach(Array(names.enumerated()), id: \.element) { index, name in
                    let selected = name == model.selectedProfile
                    Button { withAnimation(.snappy) { _ = model.selectProfile(at: index) } } label: {
                        Capsule()
                            .fill(selected ? activeColor(for: name) : Color.gray.opacity(0.45))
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
            // Swipes change the profile without an animation of their own.
            .animation(reduceMotion ? nil : .snappy, value: model.selectedProfile)
        }
    }

    /// The active pill is flat, in its profile's llama colour: the light end of the pair on a
    /// dark sidebar, the deep end on a light one, where the light end would wash out.
    private func activeColor(for name: String) -> Color {
        let p = ProfileAvatarStyle.forProfile(name).palette
        return Color(hex: colorScheme == .dark ? p.light : p.deep)
    }
}
