import SwiftUI
import AppKit
import CoveKit
import os

/// COVE_DEBUG_SWIPE=1 logs every scroll event the pager sees (subsystem io.github.rakshit087.cove, category swipe).
private let swipeLog: Logger? = ProcessInfo.processInfo.environment["COVE_DEBUG_SWIPE"] == "1"
    ? Logger(subsystem: "io.github.rakshit087.cove", category: "swipe") : nil

/// Arc-style Spaces paging for Colima profiles. A two-finger horizontal swipe on the sidebar
/// drags the content with the fingers, then snaps to the previous / next profile. At the first
/// profile the content stretches a little and springs back.
///
/// Swiping left past the last profile reveals a "New Profile" page, and creating one takes
/// intent, in two stages. First, pulling draws a lime border around a "+" tile (a trackpad tick
/// every eighth) until it closes at 70% of the sidebar width; that alone creates nothing.
/// Then, holding still there fills the tile with lime over 0.6 s ("Keep holding…"); a firm
/// double pulse marks it full ("Release to create"), and only letting go then opens the New
/// Profile sheet, which still needs a name and Create. Letting go earlier, or pulling back,
/// springs back with one soft tick, so a quick or accidental swipe never gets that far.
/// With Reduce Motion the page fades in over the sidebar and the fill fades instead of rising.
///
/// Gesture bookkeeping lives in `SwipeMachine`, which always settles a claimed swipe (see there).
private struct ProfilePager: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// How far the swipe has pulled toward the New Profile page (points, 0 when not revealing).
    @State private var pull: CGFloat = 0
    /// The hold at full pull, 0 → 1 over `holdTime`.
    @State private var fill: CGFloat = 0
    /// The hold finished: letting go opens the New Profile sheet.
    @State private var confirmed = false
    @State private var offset: CGFloat = 0
    @State private var width: CGFloat = 220
    /// Bookkeeping for the gesture in progress. A plain object, so updating it on every scroll
    /// event does not make SwiftUI redraw the sidebar; only `offset`, `pull`, `fill` and
    /// `confirmed` do. It outlives profile switches (the sidebar is not rebuilt by them).
    @State private var tracking = SwipeTracking()

    /// Pull that closes the border, as a share of the sidebar width.
    private var commitDistance: CGFloat { max(width * 0.7, 130) }
    private var progress: Double { Double(min(pull / commitDistance, 1)) }
    /// Holding still at full pull this long confirms a new profile.
    static let holdTime: TimeInterval = 0.6

    private var stage: NewProfilePage.Stage {
        confirmed ? .confirmed : (tracking.holding ? .holding : .pulling)
    }

    func body(content: Content) -> some View {
        content
            // Offset only: fading the glass sidebar made it re-render and flash at both ends.
            .offset(x: offset)
            // The page fills the strip the content has uncovered at the right edge, so the tile
            // stays centred in view as it slides in; with Reduce Motion it covers the sidebar.
            .overlay(alignment: .trailing) {
                // Always mounted (hidden at rest), so it is not rebuilt as each swipe starts.
                NewProfilePage(progress: progress, fill: fill, stage: stage, reduceMotion: reduceMotion)
                    .frame(width: reduceMotion ? width : max(-offset, 0))
                    .opacity(reduceMotion ? progress : (pull > 0 || confirmed ? 1 : 0))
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
            .onDisappear {
                uninstall()
                if tracking.machine.interrupt() != nil { abandon() }
            }
    }

    /// Dev aid: COVE_PROFILE_PEEK=0.6 holds the New Profile page at that much of the border;
    /// 1 or more is full pull, and COVE_PROFILE_FILL=0.5 (or 1, confirmed) shows the hold.
    private func peekForScreenshots() {
        let env = ProcessInfo.processInfo.environment
        guard let v = env["COVE_PROFILE_PEEK"], let f = Double(v), f > 0 else { return }
        pull = commitDistance * CGFloat(f)
        offset = reduceMotion ? 0 : -revealOffset(pull)
        if pull >= commitDistance, let h = env["COVE_PROFILE_FILL"].flatMap(Double.init) {
            fill = CGFloat(min(h, 1))
            tracking.holding = h < 1
            confirmed = h >= 1
        }
    }

    private func install() {
        guard tracking.monitors.isEmpty else { return }
        if let m = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel, handler: { event in
            handle(event) ? nil : event
        }) { tracking.monitors.append(m) }
        // Fingers scrolling never move the pointer: a move or click means the swipe is over.
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDown, .rightMouseDown], handler: { event in
            if tracking.machine.isClaimed { apply(tracking.machine.handle(.pointer, at: event.timestamp)) }
            return event
        }) { tracking.monitors.append(m) }
        // Losing key or active status can swallow the end event.
        let center = NotificationCenter.default
        for name in [NSWindow.didResignKeyNotification, NSApplication.didResignActiveNotification] {
            tracking.observers.append(center.addObserver(forName: name, object: nil, queue: .main) { _ in
                if tracking.machine.interrupt() != nil { abandon() }
            })
        }
        // Last resort for an end that never arrives.
        tracking.watchdog = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
            if let d = tracking.machine.watchdog(now: ProcessInfo.processInfo.systemUptime) { apply(d) }
        }
    }

    private func uninstall() {
        tracking.monitors.forEach(NSEvent.removeMonitor)
        tracking.monitors.removeAll()
        tracking.observers.forEach(NotificationCenter.default.removeObserver)
        tracking.observers.removeAll()
        tracking.watchdog?.invalidate()
        tracking.watchdog = nil
    }

    /// Returns true when the event is consumed.
    ///
    /// The sidebar's scroll view takes over the whole gesture once it sees its start, so the
    /// start and the first few points of movement are held back here until the direction is
    /// clear: horizontal swipes are ours; vertical ones get the held events replayed to the list.
    private func handle(_ event: NSEvent) -> Bool {
        swipeLog?.info("phase=\(event.phase.rawValue, privacy: .public) mom=\(event.momentumPhase.rawValue, privacy: .public) dx=\(event.scrollingDeltaX, privacy: .public) dy=\(event.scrollingDeltaY, privacy: .public) machine=\(String(describing: tracking.machine.phase), privacy: .public) pull=\(pull, privacy: .public)")
        let input: SwipeMachine.Input
        if event.phase == [] {
            guard event.momentumPhase != [] else { return false }
            input = .momentum
        } else if event.phase.contains(.mayBegin) || event.phase.contains(.began) {
            // Only a gesture that starts over the sidebar of the key window is ours. Its later
            // events count wherever the pointer is.
            var inside = false
            if let window = event.window, window.isKeyWindow {
                let p = event.locationInWindow
                let h = window.contentView?.bounds.height ?? 0
                inside = tracking.frameInWindow.contains(CGPoint(x: p.x, y: h - p.y))
            }
            input = .start(inside: inside, precise: event.hasPreciseScrollingDeltas)
        } else if event.phase.contains(.changed) {
            input = .change(dx: event.scrollingDeltaX, dy: event.scrollingDeltaY)
        } else {
            input = .end
        }
        let wasUndecided = tracking.machine.phase == .undecided
        let d = tracking.machine.handle(input, at: event.timestamp)
        if d.replayHeld, let window = event.window {
            let held = tracking.heldEvents
            tracking.heldEvents.removeAll()
            held.forEach(window.sendEvent)
        } else if tracking.machine.phase == .undecided && d.consume {
            tracking.heldEvents.append(event)
        } else if wasUndecided || tracking.machine.phase != .undecided {
            tracking.heldEvents.removeAll()
        }
        apply(d)
        return d.consume
    }

    private func apply(_ d: SwipeMachine.Decision) {
        if let s = d.settle { finish(translation: s) }
        if d.abandon { abandon() }
        if let t = d.track { track(t) }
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
            let full = pull >= commitDistance
            if full && !tracking.holding && !confirmed {
                beginHold()
            } else if !full && (tracking.holding || confirmed) {
                endHold()
            }
            if !full { tickBorder() }
            return
        }
        if pull > 0 || tracking.holding || confirmed { resetHold() }
        pull = 0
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
    private var haptics: any NSHapticFeedbackPerformer { NSHapticFeedbackManager.defaultPerformer }

    /// One tick each time the border passes a new eighth (once per step until you pull back).
    private func tickBorder() {
        let step = min(Int(progress * Double(Self.borderSteps)), Self.borderSteps - 1)
        if step > tracking.tickedStep { haptics.perform(.alignment, performanceTime: .now) }
        tracking.tickedStep = step
    }

    /// The border closed: start filling. Only a hold that lasts `holdTime` confirms.
    private func beginHold() {
        tracking.holding = true
        tracking.tickedStep = Self.borderSteps
        haptics.perform(.levelChange, performanceTime: .now)
        withAnimation(.linear(duration: Self.holdTime)) { fill = 1 }
        let work = DispatchWorkItem {
            guard tracking.holding else { return }
            tracking.holding = false
            confirmed = true
            haptics.perform(.levelChange, performanceTime: .now)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                haptics.perform(.generic, performanceTime: .now)
            }
        }
        tracking.holdWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.holdTime, execute: work)
    }

    /// Pulled back below full: drain the fill with one soft tick.
    private func endHold() {
        resetHold()
        haptics.perform(.alignment, performanceTime: .now)
    }

    private func resetHold() {
        tracking.holdWork?.cancel()
        tracking.holdWork = nil
        tracking.holding = false
        confirmed = false
        withAnimation(.easeOut(duration: 0.15)) { fill = 0 }
    }

    /// 1:1 up to the full sidebar width, damped beyond it.
    private func revealOffset(_ r: CGFloat) -> CGFloat {
        r <= width ? r : width + 40 * (1 - exp(-(r - width) / 120))
    }

    private func springBack() {
        let wasHolding = tracking.holding
        resetHold()
        withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.35, dampingFraction: 0.8)) {
            offset = 0; pull = 0
        }
        tracking.tickedStep = 0
        if wasHolding { haptics.perform(.alignment, performanceTime: .now) }
    }

    /// A swipe that lost its end: put everything back, open nothing, switch nothing.
    private func abandon() {
        springBack()
    }

    private func finish(translation t: CGFloat) {
        if confirmed {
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

private final class SwipeTracking {
    var machine = SwipeMachine()
    /// The gesture's start and first movement, held back until its direction is clear.
    var heldEvents: [NSEvent] = []
    /// Last border step (0…borderSteps) that played a tick, so each step ticks once per pass.
    var tickedStep = 0
    /// At full pull and filling, not yet confirmed.
    var holding = false
    var holdWork: DispatchWorkItem?
    /// The sidebar's frame in window coordinates (top-left origin).
    var frameInWindow: CGRect = .zero
    var monitors: [Any] = []
    var observers: [NSObjectProtocol] = []
    var watchdog: Timer?
}

extension View {
    /// Two-finger swipe paging between Colima profiles (Arc "Spaces" style).
    func profilePager() -> some View { modifier(ProfilePager()) }
}

/// The page that slides in from the right when swiping past the last profile. The "+" tile
/// starts colourless; a lime border draws clockwise from the top centre as `progress` goes
/// 0 → 1; holding there fills it with lime from the bottom (`fill`); once full (`.confirmed`)
/// the "+" turns dark. The line under it says what to do next.
struct NewProfilePage: View {
    enum Stage { case pulling, holding, confirmed }
    let progress: Double
    var fill: CGFloat = 0
    var stage: Stage = .pulling
    var reduceMotion = false

    var body: some View {
        let tile = Brand.Metrics.newProfileTile
        let shape = TileOutline(cornerRadius: tile * 0.28)
        let line: CGFloat = 2.5
        let done = stage == .confirmed
        VStack(spacing: 10) {
            Image(systemName: "plus")
                .font(.system(size: tile * 0.42, weight: .semibold))
                .foregroundStyle(done ? AnyShapeStyle(Color.black.opacity(0.82)) : AnyShapeStyle(.secondary))
                .frame(width: tile, height: tile)
                // The fill rises from the bottom while you hold (fades with Reduce Motion).
                .background(shape.fill(Brand.selection)
                    .mask(alignment: .bottom) {
                        Rectangle().frame(height: reduceMotion ? tile : tile * fill)
                    }
                    .opacity(reduceMotion ? Double(fill) : 1))
                // A faint neutral outline, so the tile is there before any colour.
                .overlay(shape.inset(by: line / 2).stroke(.secondary.opacity(0.35), lineWidth: 1))
                // The lime border, drawn as far as the pull has gone (faded in with Reduce Motion).
                .overlay(shape.inset(by: line / 2)
                    .trim(from: 0, to: reduceMotion ? 1 : progress)
                    .stroke(Brand.selection, style: StrokeStyle(lineWidth: line, lineCap: .round))
                    .opacity(reduceMotion ? progress : 1))
                .scaleEffect(reduceMotion ? 1 : 0.85 + 0.15 * progress + (done ? 0.04 : 0))
            // The label shows once the revealed strip is wide enough for it; until then an
            // empty slot of the same height keeps the tile from jumping.
            ViewThatFits(in: .horizontal) {
                label
                label.hidden().frame(width: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(reduceMotion ? AnyShapeStyle(.background) : AnyShapeStyle(.clear))
        .animation(reduceMotion ? .easeInOut(duration: 0.15) : .spring(response: 0.22, dampingFraction: 0.65), value: done)
        .accessibilityHidden(true)
    }

    private var hint: String {
        switch stage {
        case .pulling: "New Profile"
        case .holding: "Keep holding…"
        case .confirmed: "Release to create"
        }
    }

    private var label: some View {
        Text(hint)
            .font(.callout.weight(stage == .confirmed ? .semibold : .regular))
            .foregroundStyle(stage == .confirmed ? AnyShapeStyle(Brand.selectionText) : AnyShapeStyle(.secondary))
            .opacity(min(progress * 1.5, 1))
            .lineLimit(1).fixedSize()
            .contentTransition(.opacity)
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let names = model.profileNames
        if names.count > 1 {
            HStack(spacing: 8) {
                ForEach(Array(names.enumerated()), id: \.element) { index, name in
                    let selected = name == model.selectedProfile
                    Button { withAnimation(.snappy) { _ = model.selectProfile(at: index) } } label: {
                        Capsule()
                            .fill(selected ? Brand.running : Color.gray.opacity(0.45))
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

}
