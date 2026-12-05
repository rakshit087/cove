import SwiftUI
import CoveKit

enum ContainerDetailTab: String, CaseIterable, Identifiable {
    case info = "Info", logs = "Logs"
    var id: String { rawValue }
}

/// Detail pane for the selected container: the same header bar as a group's pane, then the
/// Info / Logs switch, then that tab.
struct ContainerDetailView: View {
    let container: ContainerSummary?
    let docker: any DockerAPI
    let store: ContainersStore
    @Binding var tab: ContainerDetailTab

    var body: some View {
        if let container {
            content(container)
        } else {
            // Nothing to switch between yet, so no Info / Logs control.
            ContentUnavailableView {
                Label("No Container Selected", systemImage: "shippingbox")
            } description: {
                Text(store.containers.isEmpty ? "Containers you run will show their details and logs here."
                                              : "Select a container to see its details and logs.")
            }
            .foregroundStyle(.secondary)
        }
    }

    /// Info / Logs, centred under the header, with the group pane's gap above it.
    private var tabBar: some View {
        Picker("View", selection: $tab) {
            ForEach(ContainerDetailTab.allCases) { Text($0.rawValue).tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
        .frame(maxWidth: .infinity)
        .padding(.top, Brand.Metrics.detailPaddingH)
        .padding(.bottom, Brand.Metrics.barPaddingV)
    }

    private func content(_ container: ContainerSummary) -> some View {
        VStack(spacing: 0) {
            Divider()
            header(container)
            Divider()
            tabBar
            Group {
                switch tab {
                case .info: ContainerInfoTab(container: container, docker: docker)
                case .logs: ContainerLogsTab(containerID: container.id, docker: docker)
                }
            }
            // Fresh state (and cancelled log stream) when the selection changes.
            .id(container.id)
        }
    }

    /// Tile, name and status, with Start, Stop, Restart and Delete (and Open in Browser when
    /// a port is published), like the group pane's header.
    private func header(_ c: ContainerSummary) -> some View {
        DetailHeader(title: c.displayName, subtitle: c.status) {
            ContainerIconTile(image: c.image, state: c.state, size: 32)
        } actions: {
            if store.busy.contains(c.id) {
                ProgressView().controlSize(.small).frame(width: 24, height: 20)
            } else {
                Button { store.run(.start, [c.id]) } label: { Label("Start", systemImage: "play.fill") }
                    .disabled(c.isRunning)
                    .help("Start \(c.displayName)")
                Button { store.run(.stop, [c.id]) } label: { Label("Stop", systemImage: "stop.fill") }
                    .disabled(!c.isRunning)
                    .help("Stop \(c.displayName)")
                Button { store.run(.restart, [c.id]) } label: { Label("Restart", systemImage: "arrow.clockwise") }
                    .disabled(!c.isRunning)
                    .help("Restart \(c.displayName)")
            }
            if let port = c.firstPublishedPort {
                Button { Browser.open(port: port) } label: { Label("Open in Browser", systemImage: "safari") }
                    .help("Open localhost:\(port) in the browser")
            }
            Button { store.confirmDelete([c]) } label: { Label("Delete…", systemImage: "trash") }
                .disabled(store.busy.contains(c.id))
                .help("Delete \(c.displayName)…")
        }
    }
}
