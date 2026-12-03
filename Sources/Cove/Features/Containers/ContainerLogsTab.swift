import SwiftUI
import Observation
import CoveKit

struct LogEntry: Identifiable, Hashable {
    let id: Int
    let stream: LogLine.Stream
    let text: String
}

/// Streams container logs; batches UI updates and caps memory.
@MainActor
@Observable
final class LogsModel {
    private(set) var entries: [LogEntry] = []
    private(set) var failure: String?
    private(set) var finished = false

    @ObservationIgnored private var pending: [LogEntry] = []
    @ObservationIgnored private var nextID = 0
    private let maxEntries = 10_000

    func clear() { entries.removeAll(); pending.removeAll() }

    func stream(docker: any DockerAPI, id: String) async {
        entries = []; pending = []; failure = nil; finished = false
        let flusher = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                self?.flush()
            }
        }
        defer { flusher.cancel() }
        do {
            for try await line in docker.logs(id: id, tail: 500, follow: true) {
                pending.append(LogEntry(id: nextID, stream: line.stream, text: line.text))
                nextID += 1
            }
            finished = true
        } catch is CancellationError {
        } catch { failure = error.localizedDescription }
        flush()
    }

    private func flush() {
        guard !pending.isEmpty else { return }
        entries.append(contentsOf: pending)
        pending.removeAll()
        if entries.count > maxEntries { entries.removeFirst(entries.count - maxEntries) }
    }
}

struct ContainerLogsTab: View {
    let containerID: String
    let docker: any DockerAPI

    @State private var model = LogsModel()
    @State private var filter = ""
    @State private var wrap = true
    @State private var atBottom = true

    private static let bottomID = "logs-bottom"

    private var visible: [LogEntry] {
        let q = filter.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return model.entries }
        return model.entries.filter { $0.text.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        VStack(spacing: 0) {
            controls
            Divider()
            content
        }
        .task(id: containerID) { await model.stream(docker: docker, id: containerID) }
    }

    private var controls: some View {
        HStack(spacing: 8) {
            TextField("Filter", text: $filter, prompt: Text("Filter lines"))
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)
            Toggle(isOn: $wrap) { Image(systemName: "text.append") }
                .toggleStyle(.button).controlSize(.small)
                .help("Wrap lines")
            Button { model.clear() } label: { Image(systemName: "xmark.bin") }
                .controlSize(.small)
                .help("Clear logs")
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
    }

    @ViewBuilder
    private var content: some View {
        let lines = visible
        if let failure = model.failure, model.entries.isEmpty {
            ContentUnavailableView("Could Not Read Logs", systemImage: "exclamationmark.triangle", description: Text(failure))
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

    private func logView(_ lines: [LogEntry]) -> some View {
        ScrollViewReader { proxy in
            ScrollView(wrap ? .vertical : [.vertical, .horizontal]) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(lines) { line in
                        Text(line.text.isEmpty ? " " : line.text)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(line.stream == .stderr ? Color.red : Color.primary)
                            .lineLimit(wrap ? nil : 1)
                            .fixedSize(horizontal: !wrap, vertical: true)
                            .textSelection(.enabled)
                            .frame(maxWidth: wrap ? .infinity : nil, alignment: .leading)
                    }
                    Color.clear.frame(height: 1).id(Self.bottomID)
                        .onAppear { atBottom = true }
                        .onDisappear { atBottom = false }
                }
                .padding(8)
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
                    .buttonStyle(.borderedProminent).controlSize(.small)
                    .padding(10)
                    .help("Jump to latest")
                }
            }
        }
    }
}
