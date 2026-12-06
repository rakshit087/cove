import SwiftUI
import CoveKit

/// The profile switcher: a VM glyph, the profile's status dot and its name, so the pill reads
/// as "which Colima VM" rather than a plain label. The menu lists every profile with its status.
struct ProfilePicker: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Menu {
            Section("Profiles") {
                Picker("Profile", selection: $model.selectedProfile) {
                    ForEach(names, id: \.self) { name in
                        Label {
                            Text(ColimaProfile.displayName(for: name))
                        } icon: {
                            menuDot(for: name)
                        }
                        .tag(name)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
            Divider()
            Button { model.showNewProfile = true } label: { Label("New Profile…", systemImage: "plus") }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            Button { model.showEditProfile = true } label: { Label("Edit Profile…", systemImage: "slider.horizontal.3") }
                .disabled(!model.canEditProfile)
        } label: {
            // A toolbar menu keeps only one image and the title of its label, and tints a
            // template image with the accent colour, so the glyph and dot are drawn as one image.
            Label {
                Text(model.selectedProfileTitle)
            } icon: {
                Image(nsImage: ProfileGlyph.image(selectedDotState))
            }
            .labelStyle(.titleAndIcon)
        }
        .menuIndicator(.visible)
        .help("Colima profile — switch or create")
        .accessibilityLabel("Colima profile \(model.selectedProfileTitle), \(model.vmState.label)")
        .disabled(model.vmState.isBusy)
    }

    /// Known profiles, plus the selected one when it has not been created yet.
    private var names: [String] { model.profileNames }

    private var selectedDotState: ProfileGlyph.DotState {
        switch model.vmState {
        case .running: .running
        case .starting, .stopping: .busy
        case .stuck: .stuck
        default: .stopped
        }
    }

    /// Menu items take an image, so the dot is an SF Symbol: filled lime when running, a hollow
    /// grey ring otherwise.
    private func menuDot(for name: String) -> some View {
        let running = model.profiles.first { $0.name == name }?.isRunning == true
        return Image(systemName: running ? "circle.fill" : "circle")
            .symbolRenderingMode(.palette)
            .foregroundStyle(running ? Brand.running : Color.gray)
    }
}

/// The profile pill's image: a server-rack glyph in the secondary label colour, then the status
/// dot (lime running, amber starting or stopping, red stuck, a hollow ring stopped). Drawn when
/// shown, so the colours follow light and dark mode.
enum ProfileGlyph {
    enum DotState { case running, busy, stuck, stopped }

    static func image(_ state: DotState) -> NSImage {
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
        let rack = NSImage(systemSymbolName: "server.rack", accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
        let rackSize = rack?.size ?? NSSize(width: 16, height: 14)
        let dot: CGFloat = 7, gap: CGFloat = 5, trailing: CGFloat = 3
        let size = NSSize(width: rackSize.width + gap + dot + trailing, height: max(rackSize.height, 16))
        let image = NSImage(size: size, flipped: false) { _ in
            if let rack {
                let tinted = rack.withSymbolConfiguration(.init(paletteColors: [.secondaryLabelColor])) ?? rack
                tinted.draw(in: NSRect(x: 0, y: (size.height - rackSize.height) / 2,
                                       width: rackSize.width, height: rackSize.height))
            }
            let r = NSRect(x: rackSize.width + gap, y: (size.height - dot) / 2, width: dot, height: dot)
            switch state {
            case .running: NSColor(Brand.running).setFill(); NSBezierPath(ovalIn: r).fill()
            case .busy: NSColor(Brand.statusWarning).setFill(); NSBezierPath(ovalIn: r).fill()
            case .stuck: NSColor.systemRed.setFill(); NSBezierPath(ovalIn: r).fill()
            case .stopped:
                let ring = NSBezierPath(ovalIn: r.insetBy(dx: 0.75, dy: 0.75))
                ring.lineWidth = 1.5
                NSColor.secondaryLabelColor.setStroke(); ring.stroke()
            }
            return true
        }
        image.isTemplate = false
        return image
    }
}

/// Icon-only Start / Stop button: play when stopped, stop when running, a spinner while it
/// starts or stops. Its menu holds Restart, Force Stop and Delete. The tooltip and VoiceOver
/// label name the action and the profile.
struct VMPowerControl: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let name = model.selectedProfileTitle
        switch model.vmState {
        case .notInstalled, .unknown:
            Button { } label: { Label("Start", systemImage: "play.fill") }
                .labelStyle(.iconOnly)
                .disabled(true)
                .help("Colima is not available")
        case .starting, .stopping:
            let verb = model.vmState == .starting ? "Starting" : "Stopping"
            // An animated symbol rather than a ProgressView: the toolbar draws that spinner in
            // the system appearance, so it vanished when the app was light and the system dark.
            busyGlyph
                .frame(width: 28)
                .help("\(verb) \(name)…")
                .accessibilityLabel("\(verb) \(name)")
        case .stopped:
            Menu {
                deleteButton
            } label: {
                Label("Start", systemImage: "play.fill")
            } primaryAction: {
                model.start()
            }
            .labelStyle(.iconOnly)
            .help("Start \(name)")
            .accessibilityLabel("Start \(name)")
        case .running, .stuck:
            let stuck = model.vmState == .stuck
            Menu {
                Button { model.restart() } label: { Label("Restart", systemImage: "arrow.clockwise") }
                Button { model.stop(force: true) } label: { Label("Force Stop", systemImage: "exclamationmark.octagon") }
                Divider()
                deleteButton
            } label: {
                Label("Stop", systemImage: "stop.fill")
            } primaryAction: {
                model.stop(force: stuck)
            }
            .labelStyle(.iconOnly)
            .help(stuck ? "Force stop \(name)" : "Stop \(name)")
            .accessibilityLabel(stuck ? "Force stop \(name)" : "Stop \(name)")
        }
    }

    @ViewBuilder private var busyGlyph: some View {
        if #available(macOS 15, *) {
            Image(systemName: "progress.indicator")
                .symbolEffect(.variableColor.iterative, options: .repeating)
        } else {
            Image(systemName: "hourglass")
        }
    }

    private var deleteButton: some View {
        Button(role: .destructive) { model.requestDelete() } label: {
            Label("Delete Profile…", systemImage: "trash")
        }
        .disabled(model.currentProfile == nil)
    }
}

/// Profile picker, then the Start / Stop pill at the far right of the toolbar.
/// Each screen adds this after its own items so the pill stays trailing-most.
struct VMToolbarItems: ToolbarContent {
    var body: some ToolbarContent {
        if #available(macOS 26, *) {
            ToolbarSpacer(.fixed, placement: .primaryAction)
            ToolbarItem(placement: .primaryAction) { ProfilePicker() }
            // Own glass capsule: the spacer splits it from the profile picker's group.
            ToolbarSpacer(.fixed, placement: .primaryAction)
            ToolbarItem(placement: .primaryAction) { VMPowerControl() }
        } else {
            ToolbarItem(placement: .primaryAction) { ProfilePicker() }
            ToolbarItem(placement: .primaryAction) { VMPowerControl() }
        }
    }
}
