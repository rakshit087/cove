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

    var isBusy: Bool { self == .starting || self == .stopping }
}
