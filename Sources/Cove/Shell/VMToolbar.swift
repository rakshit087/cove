import SwiftUI
import CoveKit

/// The profile switcher: the profile's llama (its colours and pattern come from its name; grey
/// when stopped) and its name. The menu lists every profile with its llama.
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
                            Image(nsImage: ProfileAvatarImage.make(name, status: model.avatarStatus(for: name)))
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
            Divider()
            Button(role: .destructive) { model.requestDelete() } label: {
                Label("Delete Profile…", systemImage: "trash")
            }
            .disabled(!model.canDeleteProfile)
        } label: {
            // A toolbar menu keeps only one image and the title of its label, so the llama is
            // a still image (no pulse here; the power button shows the spinner).
            Label {
                Text(model.selectedProfileTitle)
            } icon: {
                Image(nsImage: ProfileAvatarImage.make(model.selectedProfile,
                                                       status: model.avatarStatus(for: model.selectedProfile),
                                                       height: 18, trailing: 3))
            }
            .labelStyle(.titleAndIcon)
        }
        .menuIndicator(.visible)
        .help("Colima profile — switch or create")
        .accessibilityLabel("Colima profile \(model.selectedProfileTitle) — \(model.vmState.label)")
        .disabled(model.vmState.isBusy)
    }

    /// Known profiles, plus the selected one when it has not been created yet.
    private var names: [String] { model.profileNames }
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
        .disabled(!model.canDeleteProfile)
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
