import SwiftUI
import CoveKit

/// CPU, memory, disk, network and status cards for one container or a whole group, added up.
/// Polls the engine every few seconds while on screen; the loop stops when the view goes away.
/// Values that need a running container show "—" when none is running.
struct StatCards: View {
    let containers: [ContainerSummary]
    let docker: any DockerAPI
    /// Status card text: "Up 2 hours" for one container, "1 of 3 running" for a group.
    let statusText: String
    /// Small line under the status, e.g. "healthy".
    var statusDetail: String? = nil

    @State private var sample: StatsSample?
    @State private var size: ContainerSize?

    static let interval: Duration = .seconds(3)

    private var running: [ContainerSummary] { containers.filter(\.isRunning) }
    /// One container: "of 256 MB" (its limit). A group: "used by 3", since the largest single
    /// limit would read like a limit for the whole group.
    private var memoryDetail: String? {
        guard let sample else { return nil }
        if containers.count > 1 { return "used by \(running.count)" }
        return sample.memoryLimit > 0 ? "of \(Fmt.bytes(sample.memoryLimit))" : nil
    }
    /// Restart polling when the set of containers or their states change.
    private var key: String { containers.map { $0.id + $0.state }.joined(separator: ",") }

    var body: some View {
        // One row of five equal cards in both panes; values shrink a little before they truncate.
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 60), spacing: Brand.Metrics.statCardSpacing), count: 5),
                  spacing: Brand.Metrics.statCardSpacing) {
            StatCard(symbol: "cpu", title: "CPU",
                     value: sample.map { String(format: "%.1f%%", $0.cpuPercent) })
            StatCard(symbol: "memorychip", title: "Memory",
                     value: sample.map { Fmt.bytes($0.memoryUsed) },
                     detail: memoryDetail)
            StatCard(symbol: "internaldrive", title: "Disk",
                     value: size.map { Fmt.bytes($0.sizeRw) },
                     detail: size.map { "\(Fmt.bytes($0.sizeRootFs)) with image" })
            StatCard(symbol: "arrow.up.arrow.down", title: "Network",
                     value: sample.map { "↓ \(Fmt.bytes($0.networkRx))" },
                     detail: sample.map { "↑ \(Fmt.bytes($0.networkTx))" })
            StatCard(symbol: "clock", title: containers.count == 1 ? "Status" : "Containers",
                     value: statusText, detail: statusDetail)
        }
        .task(id: key) { await poll() }
    }

    private func poll() async {
        sample = nil
        size = nil
        await loadSize()
        while !Task.isCancelled {
            await loadStats()
            try? await Task.sleep(for: Self.interval)
        }
    }

    private func loadStats() async {
        let ids = running.map(\.id)
        guard !ids.isEmpty else { sample = nil; return }
        let docker = docker
        let samples = await withTaskGroup(of: StatsSample?.self) { group in
            for id in ids { group.addTask { (try? await docker.stats(id: id)).map(StatsSample.init) } }
            var out: [StatsSample] = []
            for await s in group { if let s { out.append(s) } }
            return out
        }
        if !Task.isCancelled { sample = StatsSample.total(samples) }
    }

    /// Disk use changes slowly and costs more to read, so it is read once per appearance.
    private func loadSize() async {
        let docker = docker
        let sizes = await withTaskGroup(of: ContainerSize?.self) { group in
            for c in containers { group.addTask { try? await docker.containerSize(id: c.id) } }
            var out: [ContainerSize] = []
            for await s in group { if let s { out.append(s) } }
            return out
        }
        guard !Task.isCancelled, !sizes.isEmpty else { return }
        size = ContainerSize(sizeRw: sizes.reduce(0) { $0 + $1.sizeRw },
                             sizeRootFs: sizes.reduce(0) { $0 + $1.sizeRootFs })
    }
}

/// One card: white icon and title, a large value ("—" when there is none), and a detail line.
struct StatCard: View {
    let symbol: String
    let title: String
    let value: String?
    var detail: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label {
                Text(title)
            } icon: {
                Image(systemName: symbol).foregroundStyle(Brand.icon).frame(width: Brand.Metrics.controlIcon)
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
            Text(value ?? "—")
                .font(.title3.weight(.semibold).monospacedDigit())
                .foregroundStyle(value == nil ? .secondary : .primary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .contentTransition(.numericText())
            Text(detail ?? " ")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Brand.Metrics.statCardPadding)
        .background(Brand.iconTile.opacity(0.6), in: RoundedRectangle(cornerRadius: Brand.Metrics.cornerRadius + 2, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
