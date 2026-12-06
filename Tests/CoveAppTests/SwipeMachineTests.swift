import Testing
import Foundation
@testable import Cove

/// Fake scroll-event sequences through the sidebar swipe's state machine. The rule under test:
/// a claimed swipe always settles, however (or whether) its end arrives.
@Suite struct SwipeMachineTests {
    private func claimed(dx: CGFloat = -40) -> (SwipeMachine, TimeInterval) {
        var m = SwipeMachine()
        _ = m.handle(.start(inside: true, precise: true), at: 0)
        _ = m.handle(.change(dx: -6, dy: 0), at: 0.01)
        let d = m.handle(.change(dx: dx, dy: 1), at: 0.02)
        #expect(m.isClaimed)
        #expect(d.track == dx - 6)
        return (m, 0.02)
    }

    @Test func endedSettlesWithTheTranslation() {
        var (m, t) = claimed()
        let d = m.handle(.end, at: t + 0.01)
        #expect(d.settle == -46 && d.consume)
    }

    /// The end lands with the pointer outside the sidebar (or the window): still ours.
    @Test func endOutsideTheSidebarStillSettles() {
        var (m, t) = claimed()
        _ = m.handle(.change(dx: -200, dy: 0), at: t + 0.05)
        let d = m.handle(.end, at: t + 0.06)
        #expect(d.settle == -246)
    }

    /// The bug behind the stuck sidebar: a new swipe within the momentum window after the last
    /// one was dropped mid-gesture, so its end was ignored. It must track and settle.
    @Test func quickSecondSwipeIsTrackedAndSettles() {
        var (m, t) = claimed()
        _ = m.handle(.end, at: t + 0.01)
        _ = m.handle(.momentum, at: t + 0.05)
        _ = m.handle(.start(inside: true, precise: true), at: t + 0.2)
        _ = m.handle(.change(dx: -12, dy: 0), at: t + 0.21)
        let tracked = m.handle(.change(dx: -30, dy: 0), at: t + 0.9)   // past the old 0.6 s timer
        #expect(tracked.track == -42)
        #expect(m.handle(.end, at: t + 1.0).settle == -42)
    }

    @Test func noEndThenANewGestureSettlesTheOldOne() {
        var (m, t) = claimed()
        let d = m.handle(.start(inside: true, precise: true), at: t + 1)
        #expect(d.settle == -46)
        #expect(m.phase == .undecided)
    }

    @Test func noEndThenPointerMoveSettles() {
        var (m, t) = claimed()
        #expect(m.handle(.pointer, at: t + 0.3).settle == -46)
        #expect(m.phase == .idle)
    }

    @Test func noEndThenMomentumSettles() {
        var (m, t) = claimed()
        let d = m.handle(.momentum, at: t + 0.1)
        #expect(d.settle == -46 && d.consume)
    }

    @Test func noEventsAtAllTheWatchdogAbandons() {
        var (m, t) = claimed()
        #expect(m.watchdog(now: t + 1) == nil)          // a deliberate pause or hold is fine
        let d = m.watchdog(now: t + SwipeMachine.watchdogTime + 0.1)
        #expect(d?.abandon == true)
        #expect(m.phase == .idle)
    }

    @Test func windowOrAppLosingFocusAbandons() {
        var (m, _) = claimed()
        #expect(m.interrupt()?.abandon == true)
        var idle = SwipeMachine()
        #expect(idle.interrupt() == nil)
    }

    @Test func cancelledSettlesLikeEnded() {
        var (m, t) = claimed()
        #expect(m.handle(.end, at: t + 0.01).settle != nil)   // cancelled maps to .end
    }

    @Test func verticalScrollGoesToTheListWithItsStart() {
        var m = SwipeMachine()
        #expect(m.handle(.start(inside: true, precise: true), at: 0).consume)
        #expect(m.handle(.change(dx: 1, dy: 4), at: 0.01).consume)   // held: not decided yet
        let d = m.handle(.change(dx: 1, dy: 8), at: 0.02)
        #expect(d.replayHeld && !d.consume)
        #expect(m.phase == .passing)
    }

    @Test func diagonalIsNotClaimed() {
        var m = SwipeMachine()
        _ = m.handle(.start(inside: true, precise: true), at: 0)
        let d = m.handle(.change(dx: 10, dy: 9), at: 0.01)
        #expect(d.replayHeld)
    }

    @Test func startsOutsideOrFromAMouseWheelAreIgnored() {
        var m = SwipeMachine()
        #expect(!m.handle(.start(inside: false, precise: true), at: 0).consume)
        #expect(!m.handle(.start(inside: true, precise: false), at: 0).consume)
        #expect(m.phase == .idle)
    }

    @Test func momentumAfterASwipeIsSwallowedThenNot() {
        var (m, t) = claimed()
        _ = m.handle(.end, at: t)
        #expect(m.handle(.momentum, at: t + 0.3).consume)
        #expect(!m.handle(.momentum, at: t + SwipeMachine.coastTime + 0.1).consume)
    }
}
