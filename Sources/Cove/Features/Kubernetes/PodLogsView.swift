import SwiftUI
import Observation
import CoveKit

/// Small copy-to-clipboard button that shows a checkmark for a moment.
struct KubeCopyButton: View {
    let value: String
    var help = "Copy"
    @State private var copied = false

    var body: some View {
        Button {
            Pasteboard.copy(value)
            copied = true
            Task { try? await Task.sleep(for: .seconds(1.2)); copied = false }
        } label: {
            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                .frame(width: Brand.Metrics.controlIcon, height: Brand.Metrics.controlIcon)
        }
        .buttonStyle(.borderless)
        .help(help)
        .accessibilityLabel(help)
    }
}

/// Streams `kubectl logs -f` for one container; batches UI updates and caps memory.
@MainActor
@Observable
final class PodLogsModel {
    struct Line: Identifiable, Hashable { let id: Int; let text: String }

    private(set) var lines: [Line] = []
    private(set) var failure: String?
    private(set) var finished = false

    @ObservationIgnored private var pending: [Line] = []
    @ObservationIgnored private var nextID = 0
    private let maxLines = 10_000

    func clear() { lines.removeAll(); pending.removeAll() }

    func stream(kube: any KubernetesAPI, pod: K8sPod, container: String?) async {
        lines = []; pending = []; failure = nil; finished = false
        let flusher = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                self?.flush()
            }
        }
        defer { flusher.cancel() }
        do {
            for try await text in kube.podLogs(namespace: pod.namespace, name: pod.name, container: container,
                                               tail: 500, follow: true) {
                pending.append(Line(id: nextID, text: text))
                nextID += 1
            }
            finished = true
        } catch is CancellationError {
        } catch { failure = error.localizedDescription }
        flush()
    }

    private func flush() {
        guard !pending.isEmpty else { return }
        lines.append(contentsOf: pending)
        pending.removeAll()
        if lines.count > maxLines { lines.removeFirst(lines.count - maxLines) }
    }
}

struct PodLogsView: View {
    let pod: K8sPod
    let kube: any KubernetesAPI

    @State private var model = PodLogsModel()
    @State private var container: String?
    @State private var filter = ""
    @State private var wrap = true
    @State private var atBottom = true

    private static let bottomID = "pod-logs-bottom"

    private var visible: [PodLogsModel.Line] {
        let q = filter.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return model.lines }
        return model.lines.filter { $0.text.localizedCaseInsensitiveContains(q) }
    }

    /// Restart the stream when the pod is replaced or the container changes.
    private var streamKey: String { "\(pod.id)|\(container ?? "")" }

    var body: some View {
        VStack(spacing: 0) {
            controls
            Divider()
            content
        }
        .onAppear { if container == nil { container = pod.containers.first?.name } }
        .task(id: streamKey) {
            guard container != nil || pod.containers.isEmpty else { return }
            await model.stream(kube: kube, pod: pod, container: container)
        }
    }

    private var controls: some View {
        HStack(spacing: Brand.Metrics.barSpacing) {
            SearchField(text: $filter, prompt: "Filter lines", systemImage: "line.3.horizontal.decrease")
            if pod.containers.count > 1 {
                Picker("Container", selection: $container) {
                    ForEach(pod.containers, id: \.name) { Text($0.name).tag(Optional($0.name)) }
                }
                .labelsHidden()
                .fixedSize()
                .help("Container to show logs for")
            }
            Spacer(minLength: 0)
            HStack(spacing: 4) {
                HeaderToggle(isOn: $wrap, title: "Wrap Lines", systemImage: "text.append")
                    .help(wrap ? "Turn off line wrapping" : "Wrap long lines")
                Button { model.clear() } label: { Label("Clear Logs", systemImage: "xmark.bin") }
                    .disabled(model.lines.isEmpty)
                    .help("Clear the lines shown so far")
            }
            .modifier(PanelControlStyle(size: .small))
        }
        .padding(.horizontal, Brand.Metrics.barPaddingH)
        .padding(.vertical, Brand.Metrics.barPaddingV)
    }

    @ViewBuilder
    private var content: some View {
        let lines = visible
        if let failure = model.failure, model.lines.isEmpty {
            ContentUnavailableView("Could Not Read Logs", systemImage: "exclamationmark.triangle",
                                   description: Text(failure))
        } else if lines.isEmpty {
            if filter.isEmpty {
                ContentUnavailableView("No Logs", systemImage: "text.alignleft",
                                       description: Text(model.finished ? "This container has no output." : "Waiting for output…"))
            } else {
                ContentUnavailableView.search(text: filter)
            }
        } else {
            logView(lines)
        }
    }

    private func logView(_ lines: [PodLogsModel.Line]) -> some View {
        ScrollViewReader { proxy in
            ScrollView(wrap ? .vertical : [.vertical, .horizontal]) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(lines) { line in
                        Text(line.text.isEmpty ? " " : line.text)
                            .font(Brand.Typography.codeSmall)
                            .padding(.vertical, 1)
                            .lineLimit(wrap ? nil : 1)
                            .fixedSize(horizontal: !wrap, vertical: true)
                            .textSelection(.enabled)
                            .frame(maxWidth: wrap ? .infinity : nil, alignment: .leading)
                    }
                    Color.clear.frame(height: 1).id(Self.bottomID)
                        .onAppear { atBottom = true }
                        .onDisappear { atBottom = false }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
            .background(Color(nsColor: .textBackgroundColor))
            .onChange(of: lines.last?.id) {
                if atBottom { proxy.scrollTo(Self.bottomID, anchor: .bottom) }
            }
            .onAppear { proxy.scrollTo(Self.bottomID, anchor: .bottom) }
            .overlay(alignment: .bottomTrailing) {
                if !atBottom {
                    Button { withAnimation { proxy.scrollTo(Self.bottomID, anchor: .bottom) } } label: {
                        Image(systemName: "arrow.down.to.line")
                    }
                    .buttonStyle(.borderedProminent).tint(Brand.accent).controlSize(.small)
                    .padding(10)
                    .help("Jump to latest")
                }
            }
        }
    }
}
