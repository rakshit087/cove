import SwiftUI
import AppKit
import CoveKit

/// Arc-style Spaces paging for Colima profiles. A two-finger horizontal swipe on the sidebar
/// drags the content with the fingers, then snaps to the previous / next profile. At the first
/// and last profile the content stretches a little and springs back.
///
/// Swiping right on the first profile (where there is no previous one) shows a ring at the
/// sidebar's right edge, level with the pointer, that fills with the swipe. Let go once it is full to open the New Profile sheet; let go early and it
/// empties again.
private struct ProfilePager: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 0…1: how full the new-profile ring is. Follows the fingers, not a timer.
    @State private var ringProgress: Double = 0
    /// The ring is full: letting go now opens the New Profile sheet.
    @State private var ringArmed = false
    /// Pointer height in the sidebar when the swipe began; the ring sits level with it.
    @State private var ringY: CGFloat = 0
    @State private var offset: CGFloat = 0
    @State private var width: CGFloat = 220
    @State private var accumulated: CGFloat = 0
    @State private var monitor: Any?
    @State private var frameInWindow: CGRect = .zero

    func body(content: Content) -> some View {
        content
            .offset(x: offset)
            .opacity(1 - min(abs(offset) / max(width, 1), 1) * 0.5)
            // After `offset`, so the ring is placed against the sidebar itself: at its right
            // edge, level with the pointer, sliding in from the edge as the swipe goes on.
            .overlay(alignment: .topTrailing) {
                if ringProgress > 0 {
                    let size = Brand.Metrics.swipeRing
                    NewProfileRing(progress: ringProgress, animate: !reduceMotion)
                        .padding(.trailing, 8)
                        .offset(x: reduceMotion ? 0 : (1 - min(ringProgress * 2, 1)) * (size + 8),
                                y: max(0, ringY - size / 2))
                        .allowsHitTesting(false)
                }
            }
            .background {
                GeometryReader { geo in
                    Color.clear
                        .onAppear { width = geo.size.width }
                        .onChange(of: geo.size.width) { _, w in width = w }
                        .onChange(of: geo.frame(in: .global)) { _, f in frameInWindow = f }
                        .onAppear { frameInWindow = geo.frame(in: .global) }
                }
            }
            .onAppear(perform: install)
            .onDisappear(perform: uninstall)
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
        let inside = frameInWindow.contains(point)

        switch event.phase {
        case .began:
            accumulated = 0
            ringY = point.y - frameInWindow.minY
            dragging = inside
        case .changed:
            break
        case .ended, .cancelled:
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
            offset = reduceMotion ? 0 : rubberBand(accumulated)
            updateRing()
            return true
        }
        if event.phase == .ended || event.phase == .cancelled {
            let wasClaimed = claimed
            dragging = false; claimed = false
            guard wasClaimed else { return false }
            finish(translation: accumulated)
            accumulated = 0
            return true
        }
        return claimed
    }

    @State private var dragging = false
    @State private var claimed = false

    /// Pull toward a neighbour follows 1:1; pulling past the first / last profile is damped.
    private func rubberBand(_ t: CGFloat) -> CGFloat {
        // Swiping right (t > 0) reveals the previous profile; left (t < 0) the next.
        let idx = model.selectedProfileIndex
        let hasPrev = idx > 0, hasNext = idx < model.profileNames.count - 1
        if (t > 0 && !hasPrev) || (t < 0 && !hasNext) {
            let limit: CGFloat = 36
            return (t < 0 ? -1 : 1) * limit * (1 - exp(-abs(t) / 120))
        }
        return t
    }

    /// Raw swipe distance that fills the ring.
    private static let ringFillDistance: CGFloat = 180

    private var canCreateProfile: Bool {
        model.selectedProfileIndex == 0 && !model.vmState.isBusy && model.vmState != .notInstalled
    }

    private func updateRing() {
        guard accumulated > 0, canCreateProfile else {
            ringProgress = 0; ringArmed = false
            return
        }
        ringProgress = min(Double(accumulated / Self.ringFillDistance), 1)
        let full = ringProgress >= 1
        if full && !ringArmed {
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        }
        ringArmed = full
    }

    private func resetRing() {
        ringArmed = false
        if reduceMotion { ringProgress = 0 } else {
            withAnimation(.easeOut(duration: 0.25)) { ringProgress = 0 }
        }
    }

    private func finish(translation t: CGFloat) {
        if ringArmed {
            resetRing()
            withAnimation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.75)) { offset = 0 }
            model.showNewProfile = true
            return
        }
        resetRing()
        let threshold = width * 0.28
        let step = t > threshold ? -1 : (t < -threshold ? 1 : 0)
        guard step != 0, model.selectAdjacentProfile(step) else {
            withAnimation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.75)) { offset = 0 }
            return
        }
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

/// Progress ring shown while swiping right on the first profile. A plus while filling,
/// a checkmark when full.
struct NewProfileRing: View {
    let progress: Double
    var animate = true

    var body: some View {
        let full = progress >= 1
        ZStack {
            Circle().stroke(.quaternary, lineWidth: Brand.Metrics.swipeRingLine)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(Brand.running, style: StrokeStyle(lineWidth: Brand.Metrics.swipeRingLine, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Image(systemName: full ? "checkmark" : "plus")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(full ? AnyShapeStyle(Brand.running) : AnyShapeStyle(.secondary))
                .contentTransition(.symbolEffect(.replace))
        }
        .frame(width: Brand.Metrics.swipeRing, height: Brand.Metrics.swipeRing)
        // Grows in over the first part of the swipe.
        .scaleEffect(animate ? 0.6 + 0.4 * min(progress * 3, 1) : 1)
        .opacity(min(progress * 4, 1))
        .animation(animate ? .snappy(duration: 0.2) : nil, value: full)
        .accessibilityHidden(true)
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
