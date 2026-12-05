import SwiftUI
import AppKit
import CoveKit

enum Clipboard {
    static func copy(_ string: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
    }
}

/// Shows a copy confirmation for a moment, then clears it.
@MainActor
func flashCopied(_ flag: Binding<Bool>) {
    withAnimation(.easeOut(duration: 0.15)) { flag.wrappedValue = true }
    Task { @MainActor in
        try? await Task.sleep(for: .seconds(1.2))
        withAnimation(.easeIn(duration: 0.2)) { flag.wrappedValue = false }
    }
}

/// Small icon button that copies `value` and briefly shows a checkmark.
struct CopyButton: View {
    let value: String
    var help = "Copy"
    @State private var copied = false

    var body: some View {
        Button {
            Clipboard.copy(value)
            flashCopied($copied)
        } label: {
            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                .frame(width: Brand.Metrics.controlIcon, height: Brand.Metrics.controlIcon)
        }
        .buttonStyle(.borderless)
        .help(copied ? "Copied" : help)
        .accessibilityLabel(help)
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

/// Container state dot: theme lime when running (with a thin dark edge so it holds on the lime
/// selection), amber when paused or restarting, a hollow dimmed
/// ring when stopped. The state is in the tooltip and VoiceOver label.
struct StatusDot: View {
    let state: String
    var size: CGFloat = Brand.Metrics.dot

    var body: some View {
        ZStack {
            switch state {
            case "running":
                Circle().fill(Brand.statusRunning)
                    .overlay(Circle().strokeBorder(.black.opacity(0.28), lineWidth: max(0.75, size * 0.08)))
            case "paused", "restarting":
                Circle().fill(Brand.statusWarning)
            default:
                Circle().strokeBorder(Brand.icon.opacity(0.55), lineWidth: max(1.25, size * 0.16))
            }
        }
        .frame(width: size, height: size)
        .help(state.capitalized)
        .accessibilityLabel(state.capitalized)
    }
}

/// Published port as a small capsule. Click copies `localhost:<port>`; the context menu opens it in the browser.
struct PortCapsule: View {
    let port: Int
    @State private var copied = false
    @State private var hovering = false

    var body: some View {
        Button {
            Clipboard.copy("localhost:\(port)")
            flashCopied($copied)
        } label: {
            // The port stays in the layout so the capsule keeps its width while "Copied" shows.
            Text(String(port))
                .opacity(copied ? 0 : 1)
                .overlay { if copied { Image(systemName: "checkmark").fontWeight(.semibold) } }
                .font(.caption.monospacedDigit())
                .padding(.horizontal, 6).padding(.vertical, 1)
                .background(hovering ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.quaternary), in: Capsule())
                .fixedSize()
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Click to copy localhost:\(port). Right-click to open in browser.")
        .accessibilityLabel("Port \(port)")
        .accessibilityHint("Copies localhost:\(port)")
        .contextMenu {
            Button("Open in Browser") { Browser.open(port: port) }
            Button("Copy localhost:\(port)") { Clipboard.copy("localhost:\(port)") }
        }
    }
}
