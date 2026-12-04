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
            // When space is short the image name gives way first: full, then shortened, then hidden.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { name; image.fixedSize() }
                HStack(spacing: 8) { name; image.frame(minWidth: 56, alignment: .leading) }
                name
            }
            .layoutPriority(2)
            Spacer(minLength: 8)
            ForEach(ContainerListLogic.publishedPorts(container).prefix(3), id: \.self) { p in
                if let pub = p.publicPort { PortCapsule(port: pub) }
            }
            Text(container.status)
                .font(.callout).foregroundStyle(.secondary).lineLimit(1)
                .frame(minWidth: 90, alignment: .trailing)
                .layoutPriority(1)
            actions
        }
        .padding(.vertical, 1)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }

    private var name: some View {
        Text(container.displayName).lineLimit(1)
    }

    private var image: some View {
        Text(container.image).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            .help(container.image)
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
            .frame(width: 50, alignment: .trailing)
            .help("Actions for \(title)")
        }
    }
}
