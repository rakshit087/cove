import SwiftUI
import CoveKit

struct PullLayer: Identifiable, Hashable {
    let id: String
    var status: String
    var progress: String?
}

@MainActor
@Observable
final class PullStore {
    let docker: any DockerAPI
    var reference = ""
    private(set) var layers: [PullLayer] = []
    private(set) var summary: String?
    private(set) var errorMessage: String?
    private(set) var isPulling = false
    private(set) var isFinished = false
    private var task: Task<Void, Never>?

    init(docker: any DockerAPI) { self.docker = docker }

    var trimmedReference: String { reference.trimmingCharacters(in: .whitespacesAndNewlines) }
    var isValid: Bool { !trimmedReference.isEmpty && !trimmedReference.contains(where: \.isWhitespace) }

    func start(onFinish: @escaping @MainActor () -> Void) {
        guard isValid, !isPulling else { return }
        layers = []; summary = nil; errorMessage = nil; isFinished = false; isPulling = true
        let ref = trimmedReference
        task = Task {
            do {
                for try await p in docker.pullImage(reference: ref) {
                    if let err = p.error { errorMessage = err; continue }
                    apply(p)
                }
                if errorMessage == nil { isFinished = true }
            } catch is CancellationError {
            } catch {
                if !Task.isCancelled { errorMessage = error.friendlyMessage }
            }
            isPulling = false
            onFinish()
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
        isPulling = false
    }

    private func apply(_ p: PullProgress) {
        guard let status = p.status else { return }
        guard let id = p.id, !id.isEmpty else { summary = status; return }
        if let i = layers.firstIndex(where: { $0.id == id }) {
            layers[i].status = status
            layers[i].progress = p.progress
        } else {
            layers.append(PullLayer(id: id, status: status, progress: p.progress))
        }
    }
}

struct PullImageSheet: View {
    let docker: any DockerAPI
    var onFinish: @MainActor () -> Void = {}
    @Environment(\.dismiss) private var dismiss
    @State private var store: PullStore

    init(docker: any DockerAPI, onFinish: @escaping @MainActor () -> Void = {}) {
        self.docker = docker
        self.onFinish = onFinish
        _store = State(initialValue: PullStore(docker: docker))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Brand.Metrics.sheetSpacing) {
            SheetHeader(title: "Pull Image",
                        subtitle: "Download an image from Docker Hub or another registry.",
                        systemImage: "arrow.down.circle")

            VStack(alignment: .leading, spacing: 6) {
                Text("Image").font(Brand.Typography.fieldLabel)
                TextField("Image", text: $store.reference, prompt: Text("nginx:latest"))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.large)
                    .disabled(store.isPulling)
                    .onSubmit { store.start(onFinish: onFinish) }
                Text("Use name:tag. Without a tag, latest is pulled.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            if store.isPulling || !store.layers.isEmpty || store.summary != nil || store.errorMessage != nil {
                progressList
            }

            if let error = store.errorMessage {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                    .font(.callout)
                    .textSelection(.enabled)
            } else if store.isFinished {
                Label(store.summary ?? "Pull complete", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(Brand.running)
                    .font(.callout)
            }

            HStack {
                if store.isPulling { ProgressView().controlSize(.small) }
                Spacer()
                if store.isPulling {
                    Button("Cancel", role: .cancel) { store.cancel() }.keyboardShortcut(.cancelAction).modifier(SecondarySheetButton())
                } else if store.isFinished {
                    Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
                } else {
                    Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction).modifier(SecondarySheetButton())
                    Button("Pull") { store.start(onFinish: onFinish) }
                        .keyboardShortcut(.defaultAction).disabled(!store.isValid)
                }
            }
            .controlSize(.large)
        }
        .padding(Brand.Metrics.sheetPadding)
        .frame(width: Brand.Metrics.sheetWidthWide)
        .onDisappear { store.cancel() }
    }

    private var progressList: some View {
        List {
            if let summary = store.summary, store.layers.isEmpty {
                Text(summary).foregroundStyle(.secondary)
            }
            ForEach(store.layers) { layer in
                HStack {
                    Text(layer.id).font(.callout.monospaced())
                    Spacer()
                    Text(layer.progress.map { "\(layer.status)  \($0)" } ?? layer.status)
                        .font(.callout).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
        .listStyle(.bordered)
        .frame(height: 160)
    }
}

#Preview("Pull Image") {
    PullImageSheet(docker: MockDocker())
}
