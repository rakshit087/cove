import SwiftUI
import CoveKit

/// Profile picker with a status dot per profile.
struct ProfilePicker: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Menu {
            Picker("Profile", selection: $model.selectedProfile) {
                ForEach(names, id: \.self) { name in
                    Label {
                        Text(name)
                    } icon: {
                        Image(systemName: "circle.fill")
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(color(for: name))
                    }
                    .tag(name)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            HStack(spacing: 6) {
                StatusDot(color: color(for: model.selectedProfile))
                Text(model.selectedProfile)
            }
        }
        .menuIndicator(.visible)
        .help("Colima profile")
        .disabled(model.vmState.isBusy)
    }

    /// Known profiles, plus the selected one when it has not been created yet.
    private var names: [String] {
        var n = model.profiles.map(\.name)
        if !n.contains(model.selectedProfile) { n.insert(model.selectedProfile, at: 0) }
        return n
    }

    private func color(for name: String) -> Color {
        model.profiles.first { $0.name == name }?.isRunning == true ? .green : .gray
    }
}

/// Capsule showing the VM state of the selected profile.
struct VMStatePill: View {
    let state: VMState

    var body: some View {
        HStack(spacing: 6) {
            if state.isBusy {
                ProgressView().controlSize(.mini)
            } else {
                StatusDot(color: state.tint)
            }
            Text(state.label)
                .font(.callout)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 3)
        .background(.quaternary, in: Capsule())
        .help("VM state: \(state.label)")
        .accessibilityElement(children: .combine)
    }
}

/// Start / Stop button. Its menu holds Restart, Force Stop and Delete.
struct VMPowerControl: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        switch model.vmState {
        case .notInstalled, .unknown:
            Button { } label: { Label("Start", systemImage: "play.fill") }
                .disabled(true)
                .help("Colima is not available")
        case .starting:
            Button { } label: { Label("Starting", systemImage: "play.fill") }
                .disabled(true)
                .help("Colima is starting")
        case .stopped:
            Menu {
                deleteButton
            } label: {
                Label("Start", systemImage: "play.fill")
            } primaryAction: {
                model.start()
            }
            .labelStyle(.titleAndIcon)
            .help("Start the Colima VM")
        case .running, .stopping, .stuck:
            Menu {
                Button { model.restart() } label: { Label("Restart", systemImage: "arrow.clockwise") }
                    .disabled(model.vmState == .stopping)
                Button { model.stop(force: true) } label: { Label("Force Stop", systemImage: "exclamationmark.octagon") }
                Divider()
                deleteButton
            } label: {
                Label("Stop", systemImage: "stop.fill")
            } primaryAction: {
                model.stop(force: model.vmState == .stuck)
            }
            .labelStyle(.titleAndIcon)
            .help(model.vmState == .stuck ? "Force stop the stuck VM" : "Stop the Colima VM")
        }
    }

    private var deleteButton: some View {
        Button(role: .destructive) { model.requestDelete() } label: {
            Label("Delete Profile…", systemImage: "trash")
        }
        .disabled(model.currentProfile == nil)
    }
}
