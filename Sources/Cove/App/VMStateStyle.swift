import SwiftUI
import CoveKit

extension VMState {
    /// Short label shown in the menu bar.
    var label: String {
        switch self {
        case .unknown: "Checking…"
        case .stopped: "Stopped"
        case .starting: "Starting"
        case .running: "Running"
        case .stopping: "Stopping"
        case .stuck: "Stuck"
        case .notInstalled: "Not installed"
        }
    }

    /// Status dot color. Running uses the Colima brand lime; the rest are system colors.
    var tint: Color {
        switch self {
        case .running: Brand.running
        case .starting, .stopping: .orange
        case .stuck: .red
        case .unknown, .stopped, .notInstalled: .gray
        }
    }

    var isBusy: Bool { self == .starting || self == .stopping }
}

/// Small filled status dot.
struct ColorDot: View {
    let color: Color
    var size: CGFloat = Brand.Metrics.dot
    var body: some View {
        Circle().fill(color).frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
