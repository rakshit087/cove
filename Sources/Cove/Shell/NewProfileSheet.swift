import SwiftUI
import CoveKit

/// Name and settings for a new Colima profile. Colima creates the profile and its VM on the
/// first Start: with "Start now" on that happens right away, otherwise the profile is selected
/// and starts with these settings when the user presses Start.
struct NewProfileSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var touched = false
    @State private var draft = ProfileDraft.defaults()
    @AppStorage("newProfileStartNow") private var startNow = true

    private var trimmed: String { name.trimmingCharacters(in: .whitespaces) }
    /// What Colima will call it: always lowercase.
    private var profileName: String { AppModel.colimaProfileName(name) }
    private var validation: String? {
        if model.profiles.contains(where: { $0.name == profileName }) {
            return "A profile named “\(ColimaProfile.displayName(for: profileName))” already exists."
        }
        return AppModel.isValidProfileName(trimmed) ? nil : "Use letters, numbers, “-” or “_”, starting with a letter or number."
    }
    private var canCreate: Bool { !trimmed.isEmpty && validation == nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: Brand.Metrics.sheetSpacing) {
                SheetHeader(title: "New Profile",
                            subtitle: "A profile is a separate Colima VM with its own containers, images and volumes.",
                            systemImage: "plus.circle")
                VStack(alignment: .leading, spacing: 6) {
                    Text("Name").font(Brand.Typography.fieldLabel)
                    HStack(spacing: 10) {
                        // The llama this name will get; it changes as you type.
                        ProfileAvatar(name: profileName.isEmpty ? "dev" : profileName, size: 28)
                            .opacity(profileName.isEmpty ? 0.5 : 1)
                            .accessibilityHidden(true)
                        TextField("Name", text: $name, prompt: Text("dev"))
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                            .controlSize(.large)
                            .onSubmit(create)
                            .onChange(of: name) { _, _ in touched = true }
                    }
                    Group {
                        if touched, !trimmed.isEmpty, let validation {
                            Label(validation, systemImage: "exclamationmark.circle.fill").foregroundStyle(.red)
                        } else if profileName != trimmed {
                            Text("Colima names profiles in lowercase, so this one will be “\(profileName)”.")
                                .foregroundStyle(.secondary)
                        } else {
                            Text("Use lowercase letters, numbers, “-” or “_”.").foregroundStyle(.secondary)
                        }
                    }
                    .font(Brand.Typography.fieldNote)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding([.horizontal, .top], Brand.Metrics.sheetPadding)

            ProfileForm(draft: $draft)
                .scrollContentBackground(.hidden)

            HStack {
                Toggle("Start now", isOn: $startNow)
                    .toggleStyle(.checkbox)
                    .help("Create the VM right away. Otherwise it is created the first time you press Start.")
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction).modifier(SecondarySheetButton())
                Button("Create", action: create)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canCreate)
            }
            .controlSize(.large)
            .padding(Brand.Metrics.sheetPadding)
        }
        .frame(width: Brand.Metrics.sheetWidthWide, height: 640)
    }

    private func create() {
        guard canCreate else { touched = true; return }
        model.prepareNewProfile(profileName, options: draft.createOptions, startNow: startNow)
        dismiss()
    }
}

#Preview {
    NewProfileSheet().environment(AppModel.preview())
}
