import SwiftUI
import CoveKit

/// Read-only details of the selected profile, from `colima status`.
struct ProfileSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var status: ColimaStatus?
    @State private var failed = false

    var body: some View {
        Form {
            Section("Selected Profile") {
                LabeledContent("Name", value: model.selectedProfileTitle)
                LabeledContent("State") {
                    HStack(spacing: 6) {
                        ColorDot(color: model.vmState.tint)
                        Text(model.vmState.label)
                    }
                }
                LabeledContent("Settings") {
                    Button("Edit Profile…") { model.showEditProfile = true }
                        .disabled(!model.canEditProfile)
                }
            }
            if let status {
                Section("Virtual Machine") {
                    row("Driver", status.driver)
                    row("Architecture", status.arch)
                    row("Runtime", status.runtime)
                    row("Mount type", status.mountType)
                    row("IP address", status.ipAddress)
                    row("Docker socket", status.dockerSocket.map { ($0.replacingOccurrences(of: "unix://", with: "") as NSString).abbreviatingWithTildeInPath }, monospaced: true)
                }
                Section("Resources") {
                    row("CPUs", status.cpu.map(String.init))
                    row("Memory", status.memory.map(Fmt.vmSize))
                    row("Disk", status.disk.map(Fmt.vmSize))
                }
            } else {
                Section {
                    Text(failed ? "Start the profile to see its details." : "Loading…")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .task(id: "\(model.selectedProfile)-\(model.vmState.rawValue)") { await load() }
    }

    @ViewBuilder
    private func row(_ title: String, _ value: String?, monospaced: Bool = false) -> some View {
        LabeledContent(title) {
            Text(value ?? "—")
                .font(monospaced ? Brand.Typography.code : .body)
                .foregroundStyle(.secondary)
                .help(value ?? "")
                .textSelection(.enabled)
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }

    private func load() async {
        do {
            status = try await model.colima.status(profile: model.selectedProfile)
            failed = false
        } catch {
            status = nil
            failed = true
        }
    }
}

#Preview {
    ProfileSettingsView().environment(AppModel.preview()).frame(width: 480, height: 420)
}
