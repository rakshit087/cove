import SwiftUI
import CoveKit

/// Changes the selected profile's settings. Colima applies them when the VM starts, so a
/// running VM is restarted (after the user confirms) and a stopped one is started.
struct EditProfileSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var original: ProfileDraft?
    @State private var draft: ProfileDraft?
    @State private var loadError: String?
    @State private var confirmRestart = false

    private var profileName: String { model.selectedProfile }
    private var title: String { ColimaProfile.displayName(for: profileName) }
    private var isRunning: Bool { model.vmState == .running || model.vmState == .stuck }
    private var changes: ColimaStartOptions? {
        guard let draft, let original else { return nil }
        return draft.changes(from: original)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SheetHeader(title: "Edit “\(title)”",
                        subtitle: isRunning
                            ? "The VM is running. Changes take effect after a restart."
                            : "Changes take effect when the VM starts.",
                        systemImage: "slider.horizontal.3")
                .padding([.horizontal, .top], Brand.Metrics.sheetPadding)

            if let original, draft != nil {
                ProfileForm(draft: Binding(get: { draft ?? original }, set: { draft = $0 }), original: original)
                    .scrollContentBackground(.hidden)
            } else {
                VStack(spacing: 8) {
                    if let loadError {
                        Label(loadError, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                    } else {
                        ProgressView().controlSize(.small)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            HStack {
                if changes != nil {
                    Button("Revert") { draft = original }
                        .modifier(SecondarySheetButton())
                }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction).modifier(SecondarySheetButton())
                Button(isRunning ? "Restart to Apply…" : "Start with Changes", action: apply)
                    .keyboardShortcut(.defaultAction)
                    .disabled(changes == nil || !model.canEditProfile)
            }
            .controlSize(.large)
            .padding(Brand.Metrics.sheetPadding)
        }
        .frame(width: Brand.Metrics.sheetWidthWide, height: 600)
        .task(id: profileName) { await load() }
        .confirmationDialog("Restart “\(title)” to apply changes?", isPresented: $confirmRestart,
                            titleVisibility: .visible) {
            Button("Restart VM") { commit() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Cove stops the VM and starts it again with the new settings. Running containers stop; "
                 + "only those with a restart policy come back on their own.")
        }
        // The profile went away or got busy underneath the sheet.
        .onChange(of: model.currentProfile == nil) { _, gone in if gone { dismiss() } }
    }

    private func apply() {
        guard changes != nil else { return }
        if isRunning { confirmRestart = true } else { commit() }
    }

    private func commit() {
        guard let changes else { return }
        model.applyProfileChanges(changes)
        dismiss()
    }

    private func load() async {
        do {
            let config = try await model.colima.config(profile: profileName)
            let d = ProfileDraft(config: config, profile: model.currentProfile)
            original = d
            draft = d
        } catch {
            loadError = "Could not read this profile's settings: \(error.localizedDescription)"
        }
    }
}

#Preview {
    EditProfileSheet().environment(AppModel.preview())
}
