import CoreGraphics
import Foundation

/// The sidebar swipe's gesture bookkeeping, apart from AppKit so it can be tested with fake
/// event sequences. `ProfilePager` feeds it each scroll event and acts on the `Decision`.
///
/// Its one promise: a swipe it has claimed always ends in a `settle`, however the gesture ends.
/// The end event may come with the pointer outside the sidebar or the window, may never come
/// (the window lost key, the app was switched away), or a new gesture may start first. So it
/// settles on the end event wherever it lands, on the next gesture's start, on momentum, on
/// a pointer move, and, as a last resort, when `watchdog` finds no event for a while.
struct SwipeMachine {
    enum Phase: Equatable {
        case idle
        /// Fingers down over the sidebar; held back until the movement shows the direction.
        case undecided
        /// A horizontal swipe the pager owns.
        case claimed
        /// A vertical scroll handed to the list.
        case passing
        /// The momentum after a claimed swipe, swallowed until `until`.
        case coasting(until: TimeInterval)
    }

    enum Input: Equatable {
        /// Phase may-begin or began. `inside`: over the sidebar; `precise`: a trackpad.
        case start(inside: Bool, precise: Bool)
        case change(dx: CGFloat, dy: CGFloat)
        /// Phase ended or cancelled.
        case end
        /// A momentum-phase event (no gesture phase).
        case momentum
        /// The pointer moved or clicked. Fingers scrolling do not move it, so a claimed swipe
        /// has ended even if its end event went missing.
        case pointer
    }

    struct Decision: Equatable {
        /// Swallow the event (the list does not see it).
        var consume = false
        /// Send the held events to the list before this one (the swipe turned out vertical).
        var replayHeld = false
        /// Follow the fingers to this translation.
        var track: CGFloat?
        /// The swipe is over: snap to a page, or spring back, from this translation.
        var settle: CGFloat?
        /// The swipe was lost (no end event): spring back without paging or creating anything.
        var abandon = false
    }

    /// Movement needed before deciding horizontal or vertical.
    static let decideAfter: CGFloat = 10
    /// Horizontal wins only when clearly so.
    static let horizontalBias: CGFloat = 1.3
    /// Momentum after a claimed swipe is swallowed this long.
    static let coastTime: TimeInterval = 0.6
    /// No event for this long while claimed: the end was lost. Long enough for a deliberate
    /// pause or the hold that confirms a new profile (fingers at rest send no events).
    static let watchdogTime: TimeInterval = 4

    private(set) var phase: Phase = .idle
    private(set) var translation: CGFloat = 0
    private var probe = CGSize.zero
    private var heldDX: CGFloat = 0
    private var lastEvent: TimeInterval = 0

    var isClaimed: Bool { phase == .claimed }

    mutating func handle(_ input: Input, at t: TimeInterval) -> Decision {
        var d = Decision()
        // A claimed swipe whose end never came: settle it before anything else.
        if phase == .claimed {
            switch input {
            case .start, .momentum, .pointer:
                d.settle = translation
                phase = .idle
            default: break
            }
        }
        if case .coasting(let until) = phase, t > until { phase = .idle }
        lastEvent = t

        switch input {
        case .start(let inside, let precise):
            if phase == .undecided { d.consume = true; return d }   // began after may-begin
            guard inside, precise else { phase = .idle; return d }
            phase = .undecided
            translation = 0; probe = .zero; heldDX = 0
            d.consume = true
        case .change(let dx, let dy):
            switch phase {
            case .undecided:
                probe.width += abs(dx); probe.height += abs(dy); heldDX += dx
                if max(probe.width, probe.height) < Self.decideAfter { d.consume = true; return d }
                if probe.width > probe.height * Self.horizontalBias {
                    phase = .claimed
                    translation = heldDX
                    d.consume = true
                    d.track = translation
                } else {
                    phase = .passing
                    d.replayHeld = true
                }
            case .claimed:
                translation += dx
                d.consume = true
                d.track = translation
            default: break
            }
        case .end:
            switch phase {
            case .claimed:
                d.settle = translation
                d.consume = true
                phase = .coasting(until: t + Self.coastTime)
            case .undecided:
                d.consume = true
                phase = .idle
            case .passing:
                phase = .idle
            default: break
            }
        case .momentum:
            if case .coasting = phase { d.consume = true }
            if d.settle != nil { d.consume = true; phase = .coasting(until: t + Self.coastTime) }
        case .pointer:
            break
        }
        return d
    }

    /// Call while claimed (or periodically). Abandons a swipe whose events stopped long ago.
    mutating func watchdog(now: TimeInterval) -> Decision? {
        guard phase == .claimed, now - lastEvent > Self.watchdogTime else { return nil }
        phase = .idle
        return Decision(abandon: true)
    }

    /// The window or app stopped receiving events: a claimed swipe will not hear its end.
    mutating func interrupt() -> Decision? {
        let was = phase
        phase = .idle
        return was == .claimed ? Decision(abandon: true) : nil
    }
}
