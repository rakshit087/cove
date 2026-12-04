import SwiftUI
import CoveKit

/// Two-line list row: name over image and status, then ports and always-visible Start/Stop and Delete.
struct ContainerRow: View {
    let container: ContainerSummary
    let isBusy: Bool
    let isSelected: Bool
    var onToggle: () -> Void
    var onDelete: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            StatusDot(state: container.state)
            VStack(alignment: .leading, spacing: 2) {
                Text(container.displayName)
                    .lineLimit(1)
                    .truncationMode(.middle)
                HStack(spacing: 4) {
                    Text(container.image).truncationMode(.middle)
                    Text("·")
                    Text(container.status).layoutPriority(1)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            .help("\(container.displayName)\n\(container.image)\n\(container.status)")
            Spacer(minLength: 6)
            if let port = ContainerListLogic.publishedPorts(container).first?.publicPort {
                PortCapsule(port: port)
            }
            actions
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }

    private var actions: some View {
        HStack(spacing: 4) {
            if isBusy {
                ProgressView().controlSize(.small).frame(width: 20, height: 18)
            } else {
                Button(action: onToggle) {
                    Label(container.isRunning ? "Stop" : "Start",
                          systemImage: container.isRunning ? "stop.fill" : "play.fill")
                }
                .help(container.isRunning ? "Stop" : "Start")
            }
            Button(role: .destructive, action: onDelete) { Label("Delete…", systemImage: "trash") }
                .help("Delete…")
                .disabled(isBusy)
        }
        .buttonStyle(.borderless)
        .labelStyle(.iconOnly)
        .foregroundStyle(isSelected ? .primary : .secondary)
        .frame(width: 48, alignment: .trailing)
    }
}

/// Header of a collapsible container group: a compose project, or the standalone containers.
struct ContainerGroupHeader: View {
    let title: String
    var systemImage = "square.stack.3d.down.right"
    let containers: [ContainerSummary]
    let store: ContainersStore

    private var runningCount: Int { containers.filter(\.isRunning).count }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage).foregroundStyle(.secondary).frame(width: 16)
            Text(title).fontWeight(.semibold)
            Text("\(runningCount) of \(containers.count) running")
                .font(.callout).foregroundStyle(.secondary)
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
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .frame(width: 48, alignment: .trailing)
            .help("Actions for \(title)")
        }
    }
}
