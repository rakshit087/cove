import SwiftUI
import CoveKit

extension VMState {
    /// Short label shown in the toolbar pill and menu bar.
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

    /// Status dot color (system semantic colors only).
    var tint: Color {
        switch self {
        case .running: .green
        case .starting, .stopping: .orange
        case .stuck: .red
        case .unknown, .stopped, .notInstalled: .gray
        }
    }

    var isBusy: Bool { self == .starting || self == .stopping }
}

/// Small filled status dot.
struct StatusDot: View {
    let color: Color
    var size: CGFloat = 8
    var body: some View {
        Circle().fill(color).frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
