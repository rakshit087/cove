import SwiftUI
import CoveKit

/// Detail pane for a selected group (a compose project, or the standalone containers): name and
/// status, the group actions, stat cards added up over its containers, and its containers.
/// Clicking a container selects it in the list.
struct ContainerGroupDetail: View {
    let title: String
    let systemImage: String
    let containers: [ContainerSummary]
    let docker: any DockerAPI
    let store: ContainersStore

    private var runningCount: Int { containers.filter(\.isRunning).count }

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: Brand.Metrics.sheetSpacing) {
                    StatCards(containers: containers, docker: docker,
                              statusText: "\(runningCount) of \(containers.count) running")
                    Text("Containers").font(.headline).padding(.top, 4)
                    VStack(spacing: 0) {
                        ForEach(containers) { c in
                            GroupMemberRow(container: c) { store.selection = c.id }
                            if c.id != containers.last?.id { Divider().padding(.leading, 44) }
                        }
                    }
                    .background(Brand.iconTile.opacity(0.6), in: RoundedRectangle(cornerRadius: Brand.Metrics.cornerRadius + 2, style: .continuous))
                }
                .padding(Brand.Metrics.detailPaddingH)
                .frame(maxWidth: Brand.Metrics.detailMaxWidth)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: systemImage).font(.system(size: 18)).foregroundStyle(Brand.icon)
                .frame(width: Brand.Metrics.controlIcon + 6)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.headline).lineLimit(1)
                Text("\(runningCount) of \(containers.count) running").font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            HStack(spacing: 2) {
                Button { store.startAll(containers) } label: { Label("Start All", systemImage: "play.fill") }
                    .disabled(runningCount == containers.count)
                    .help("Start every container in \(title)")
                Button { store.stopAll(containers) } label: { Label("Stop All", systemImage: "stop.fill") }
                    .disabled(runningCount == 0)
                    .help("Stop every container in \(title)")
                Button { store.restartAll(containers) } label: { Label("Restart All", systemImage: "arrow.clockwise") }
                    .disabled(runningCount == 0)
                    .help("Restart every container in \(title)")
                Button { store.confirmDelete(containers) } label: { Label("Delete All…", systemImage: "trash") }
                    .help("Delete every container in \(title)…")
            }
            .modifier(PanelControlStyle(size: .regular))
        }
        .padding(.horizontal, Brand.Metrics.detailPaddingH)
        .padding(.vertical, Brand.Metrics.detailPaddingV)
    }
}

/// A container inside the group pane: tile, name, image and status; click to open it.
private struct GroupMemberRow: View {
    let container: ContainerSummary
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: 10) {
                ContainerIconTile(image: container.image, state: container.state, size: 26)
                VStack(alignment: .leading, spacing: 1) {
                    Text(container.displayName).lineLimit(1)
                    Text(container.image).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
                }
                Spacer(minLength: 8)
                Text(container.status).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(hovering ? Color.primary.opacity(0.05) : .clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleButtonStyle(pressedScale: 0.98))
        .onHover { hovering = $0 }
        .help("Show \(container.displayName)")
    }
}
