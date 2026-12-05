import SwiftUI

/// A small form sheet asking for one validated name, then running an async create action.
/// Errors from the action are shown inline and keep the sheet open.
struct CreateNameSheet: View {
    let title: String
    let fieldLabel: String
    let placeholder: String
    var subtitle: String?
    var systemImage: String?
    var footnote: String?
    /// Returns a message when `name` is invalid, nil when fine.
    let validate: (String) -> String?
    let create: (String) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var touched = false
    @State private var isWorking = false
    @State private var errorMessage: String?

    private var trimmed: String { name.trimmingCharacters(in: .whitespaces) }
    private var validation: String? { validate(trimmed) }

    var body: some View {
        VStack(alignment: .leading, spacing: Brand.Metrics.sheetSpacing) {
            SheetHeader(title: title, subtitle: subtitle, systemImage: systemImage)

            VStack(alignment: .leading, spacing: 6) {
                Text(fieldLabel).font(Brand.Typography.fieldLabel)
                TextField(fieldLabel, text: $name, prompt: Text(placeholder))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.large)
                    .disabled(isWorking)
                    .onSubmit(submit)
                    .onChange(of: name) { _, _ in touched = true; errorMessage = nil }
                Group {
                    if touched, !trimmed.isEmpty, let validation {
                        Label(validation, systemImage: "exclamationmark.circle.fill").foregroundStyle(.red)
                    } else if let footnote {
                        Text(footnote).foregroundStyle(.secondary)
                    }
                }
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
            }

            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red).font(.callout).textSelection(.enabled)
            }

            HStack {
                if isWorking { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction).modifier(SecondarySheetButton())
                Button("Create", action: submit)
                    .keyboardShortcut(.defaultAction)
                    .disabled(trimmed.isEmpty || validation != nil || isWorking)
            }
            .controlSize(.large)
        }
        .padding(Brand.Metrics.sheetPadding)
        .frame(width: Brand.Metrics.sheetWidth)
    }

    private func submit() {
        guard !trimmed.isEmpty, validation == nil, !isWorking else { return }
        isWorking = true
        Task {
            do {
                try await create(trimmed)
                dismiss()
            } catch {
                errorMessage = error.friendlyMessage
                isWorking = false
            }
        }
    }
}
