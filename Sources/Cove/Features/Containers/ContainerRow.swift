import SwiftUI
import CoveKit

/// Two-line list row: name over image and status, then ports and always-visible Start/Stop and Delete.
struct ContainerRow: View {
    let container: ContainerSummary
    let isBusy: Bool
    let isSelected: Bool
    var onToggle: () -> Void
    var onDelete: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var bounce = 0

    var body: some View {
        HStack(spacing: 12) {
            ContainerIconTile(image: container.image, state: container.state, bounce: bounce)
            VStack(alignment: .leading, spacing: 3) {
                Text(container.displayName)
                    .font(.system(size: 14, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(container.image)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.head)
            }
            .help("\(container.displayName)\n\(container.image)\n\(container.status)")
            Spacer(minLength: 6)
            if let port = ContainerListLogic.publishedPorts(container).first?.publicPort {
                PortCapsule(port: port)
            }
            actions
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        // Clicking the row bounces its glyph.
        .onChange(of: isSelected) { _, selected in if selected && !reduceMotion { bounce += 1 } }
    }

    private var actions: some View {
        HStack(spacing: 0) {
            if isBusy {
                ProgressView().controlSize(.small).frame(width: RowActionTarget.size, height: RowActionTarget.size)
            } else {
                Button { onToggle(); bump() } label: {
                    Label(container.isRunning ? "Stop" : "Start",
                          systemImage: container.isRunning ? "stop.fill" : "play.fill")
                        .symbolEffect(.bounce, value: bounce)
                        .modifier(RowActionTarget())
                }
                .help(container.isRunning ? "Stop \(container.displayName)" : "Start \(container.displayName)")
                .accessibilityLabel(container.isRunning ? "Stop \(container.displayName)" : "Start \(container.displayName)")
            }
            Button(role: .destructive) { onDelete(); bump() } label: {
                Label("Delete…", systemImage: "trash").modifier(RowActionTarget())
            }
            .help("Delete \(container.displayName)…")
            .accessibilityLabel("Delete \(container.displayName)")
            .disabled(isBusy)
        }
        .buttonStyle(PressScaleButtonStyle())
        .labelStyle(.iconOnly)
        .foregroundStyle(isSelected ? .primary : .secondary)
        .frame(width: RowActionTarget.size * 2, alignment: .trailing)
    }

    private func bump() { if !reduceMotion { bounce += 1 } }
}

/// Gives a small row icon button a full-size, square click target.
struct RowActionTarget: ViewModifier {
    static let size: CGFloat = 26
    func body(content: Content) -> some View {
        content.frame(width: Self.size, height: Self.size).contentShape(Rectangle())
    }
}

/// Header of a collapsible container group: a compose project, or the standalone containers.
struct ContainerGroupHeader: View {
    let title: String
    var systemImage = "square.3.layers.3d"
    let containers: [ContainerSummary]
    let store: ContainersStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var bounce = 0

    private var runningCount: Int { containers.filter(\.isRunning).count }

    private func titleLine(count: String) -> some View {
        HStack(spacing: 8) {
            Text(title).font(.system(size: 15, weight: .semibold)).lineLimit(1).fixedSize()
            Text(count).font(.callout).foregroundStyle(.secondary).lineLimit(1).fixedSize()
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: systemImage).font(.system(size: 22)).foregroundStyle(Brand.icon).frame(width: 30)
                .symbolEffect(.bounce, value: bounce)
            ViewThatFits(in: .horizontal) {
                titleLine(count: "\(runningCount) of \(containers.count) running")
                titleLine(count: "\(runningCount)/\(containers.count)")
                Text(title).font(.system(size: 15, weight: .semibold)).lineLimit(1).truncationMode(.tail)
            }
            .help("\(title): \(runningCount) of \(containers.count) running")
            Spacer()
            Menu {
                Button("Start All", systemImage: "play.fill") { store.startAll(containers) }
                    .disabled(runningCount == containers.count)
                Button("Stop All", systemImage: "stop.fill") { store.stopAll(containers) }
                    .disabled(runningCount == 0)
                Button("Restart All", systemImage: "arrow.clockwise") { store.restartAll(containers) }
                    .disabled(runningCount == 0)
                Divider()
                Button("Delete All…", systemImage: "trash", role: .destructive) { store.confirmDelete(containers) }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .symbolEffect(.bounce, value: bounce)
            }
            .simultaneousGesture(TapGesture().onEnded { if !reduceMotion { bounce += 1 } })
            .tint(.secondary)
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .frame(width: RowActionTarget.size * 2, alignment: .trailing)
            .help("Actions for \(title)")
        }
    }
}
