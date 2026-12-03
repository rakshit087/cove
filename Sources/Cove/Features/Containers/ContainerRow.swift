import SwiftUI
import CoveKit

struct ContainerRow: View {
    let container: ContainerSummary
    let isBusy: Bool
    let isSelected: Bool
    var onToggle: () -> Void
    var onDelete: () -> Void

    @State private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
            StatusDot(state: container.state)
            Text(container.displayName).lineLimit(1)
            Text(container.image).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 8)
            ForEach(ContainerListLogic.publishedPorts(container).prefix(3), id: \.self) { p in
                if let pub = p.publicPort { PortCapsule(port: pub) }
            }
            Text(container.status)
                .font(.callout).foregroundStyle(.secondary).lineLimit(1)
                .frame(minWidth: 90, alignment: .trailing)
            actions
        }
        .padding(.vertical, 1)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }

    private var actions: some View {
        HStack(spacing: 2) {
            if isBusy {
                ProgressView().controlSize(.small).frame(width: 22, height: 18)
            } else {
                Button(action: onToggle) {
                    Image(systemName: container.isRunning ? "stop.fill" : "play.fill")
                }
                .help(container.isRunning ? "Stop" : "Start")
                Button(role: .destructive, action: onDelete) { Image(systemName: "trash") }
                    .help("Delete…")
                    .opacity(hovering || isSelected ? 1 : 0)
            }
        }
        .buttonStyle(.borderless)
        .labelStyle(.iconOnly)
        .opacity(hovering || isSelected || isBusy ? 1 : 0)
        .frame(width: 50, alignment: .trailing)
    }
}

struct ContainerGroupHeader: View {
    let group: ContainerGroup
    let store: ContainersStore

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "square.stack.3d.down.right").foregroundStyle(.secondary)
            Text(group.project).fontWeight(.medium)
            Text("\(group.runningCount) of \(group.containers.count) running")
                .font(.callout).foregroundStyle(.secondary)
            Spacer()
            Menu {
                Button("Start All", systemImage: "play.fill") { store.startAll(group.containers) }
                    .disabled(group.runningCount == group.containers.count)
                Button("Stop All", systemImage: "stop.fill") { store.stopAll(group.containers) }
                    .disabled(group.runningCount == 0)
                Button("Restart All", systemImage: "arrow.clockwise") { store.restartAll(group.containers) }
                Divider()
                Button("Delete All…", systemImage: "trash", role: .destructive) { store.confirmDelete(group.containers) }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Actions for \(group.project)")
        }
    }
}
