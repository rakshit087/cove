import SwiftUI
import AppKit
import CoveKit

enum Clipboard {
    static func copy(_ string: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
    }
}

enum Browser {
    static func open(port: Int) {
        if let url = URL(string: "http://localhost:\(port)") { NSWorkspace.shared.open(url) }
    }
}

extension ContainerSummary {
    var firstPublishedPort: Int? { ContainerListLogic.publishedPorts(self).first?.publicPort }
}

struct StatusDot: View {
    let state: String

    private var color: Color {
        switch state {
        case "running": Brand.running
        case "paused", "restarting": .orange
        default: .secondary
        }
    }

    var body: some View {
        Circle().fill(color).frame(width: 8, height: 8)
            .help(state.capitalized)
            .accessibilityLabel(state)
    }
}

/// Published port as a small capsule. Click copies `localhost:<port>`; the context menu opens it in the browser.
struct PortCapsule: View {
    let port: Int

    var body: some View {
        Button { Clipboard.copy("localhost:\(port)") } label: {
            Text(String(port))
                .font(.caption.monospacedDigit())
                .padding(.horizontal, 6).padding(.vertical, 1)
                .background(.quaternary, in: Capsule())
                .fixedSize()
        }
        .buttonStyle(.plain)
        .help("Click to copy localhost:\(port). Right-click to open in browser.")
        .contextMenu {
            Button("Open in Browser") { Browser.open(port: port) }
            Button("Copy localhost:\(port)") { Clipboard.copy("localhost:\(port)") }
        }
    }
}
