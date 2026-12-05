import SwiftUI
import CoveKit

/// Two-line list row: name over image (with the published port beside it), then always-visible
/// Start/Stop and Delete. Compose containers show their service name ("db"); the full container
/// name is in the tooltip and for VoiceOver.
struct ContainerRow: View {
    let container: ContainerSummary
    let isBusy: Bool
    let isSelected: Bool
    var onToggle: () -> Void
    var onDelete: () -> Void

    private var title: String { container.composeService ?? container.displayName }

    var body: some View {
        HStack(spacing: 12) {
            ContainerIconTile(image: container.image, state: container.state)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 14, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .accessibilityLabel(container.displayName)
                HStack(spacing: 6) {
                    Text(container.image)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    // On the subtitle line so it never squeezes the name.
                    if let port = ContainerListLogic.publishedPorts(container).first?.publicPort {
                        PortCapsule(port: port).fixedSize()
                    }
                }
            }
            .help("\(container.displayName)\n\(container.image)\n\(container.status)")
            Spacer(minLength: 6)
            actions
        }
        .frame(minHeight: Brand.Metrics.listRowContent)
        .padding(.vertical, Brand.Metrics.listRowPaddingV)
        .contentShape(Rectangle())
    }

    private var actions: some View {
        HStack(spacing: 0) {
            if isBusy {
                ProgressView().controlSize(.small).frame(width: RowActionTarget.size, height: RowActionTarget.size)
            } else {
                Button { onToggle() } label: {
                    Label(container.isRunning ? "Stop" : "Start",
                          systemImage: container.isRunning ? "stop.fill" : "play.fill")
                        .modifier(RowActionTarget())
                }
                .help(container.isRunning ? "Stop \(container.displayName)" : "Start \(container.displayName)")
                .accessibilityLabel(container.isRunning ? "Stop \(container.displayName)" : "Start \(container.displayName)")
            }
            Button(role: .destructive) { onDelete() } label: {
                Label("Delete…", systemImage: "trash").modifier(RowActionTarget())
            }
            .help("Delete \(container.displayName)…")
            .accessibilityLabel("Delete \(container.displayName)")
            .disabled(isBusy)
        }
        .buttonStyle(PressDimButtonStyle())
        .labelStyle(.iconOnly)
        .foregroundStyle(isSelected ? .primary : .secondary)
        .frame(width: RowActionTarget.size * 2, alignment: .trailing)
    }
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
    @State private var menuHover = false

    private var runningCount: Int { containers.filter(\.isRunning).count }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: systemImage).font(.system(size: 22)).foregroundStyle(Brand.icon).frame(width: 30)
            // Name only; the running count is in the detail pane, the tooltip and for VoiceOver.
            Text(title).font(.system(size: 15, weight: .semibold)).lineLimit(1).truncationMode(.tail)
                .help("\(title): \(runningCount) of \(containers.count) running")
                .accessibilityLabel(title)
                .accessibilityValue("\(runningCount) of \(containers.count) running")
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
                // Plain glyph in the same square target as the rows' trash button, so the two
                // line up in one trailing column.
                Image(systemName: "ellipsis")
                    .foregroundStyle(.secondary)
                    .modifier(RowActionTarget())
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.primary.opacity(menuHover ? 0.08 : 0)))
            }
            .menuStyle(.button)
            .buttonStyle(PressDimButtonStyle())
            .menuIndicator(.hidden)
            .fixedSize()
            .onHover { menuHover = $0 }
            .frame(width: RowActionTarget.size * 2, alignment: .trailing)
            .help("Actions for \(title)")
            .accessibilityLabel("Actions for \(title)")
        }
    }
}
