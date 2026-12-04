import SwiftUI
import CoveKit

enum ContainerDetailTab: String, CaseIterable, Identifiable {
    case info = "Info", logs = "Logs"
    var id: String { rawValue }
}

/// Inspector content for the selected container.
struct ContainerDetailView: View {
    let container: ContainerSummary?
    let docker: any DockerAPI
    let store: ContainersStore
    @State private var tab: ContainerDetailTab = .info

    var body: some View {
        if let container {
            VStack(spacing: 0) {
                header(container)
                Picker("Tab", selection: $tab) {
                    ForEach(ContainerDetailTab.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(.horizontal, 12)
                .padding(.bottom, 10)
                Divider()
                Group {
                    switch tab {
                    case .info: ContainerInfoTab(container: container, docker: docker)
                    case .logs: ContainerLogsTab(containerID: container.id, docker: docker)
                    }
                }
                // Fresh state (and cancelled log stream) when the selection changes.
                .id(container.id)
            }
        } else {
            VStack(spacing: 8) {
                Image(systemName: "shippingbox")
                    .font(.system(size: 28, weight: .light))
                    .foregroundStyle(.tertiary)
                Text("No Container Selected")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                Text("Select a container to see its details and logs.")
                    .font(.callout)
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// Name, image and status, with the container's main actions.
    private func header(_ c: ContainerSummary) -> some View {
        HStack(alignment: .center, spacing: 10) {
            StatusDot(state: c.state)
            VStack(alignment: .leading, spacing: 1) {
                Text(c.displayName).font(.headline).lineLimit(1)
                Text(c.status).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            HStack(spacing: 2) {
                if store.busy.contains(c.id) {
                    ProgressView().controlSize(.small).frame(width: 24, height: 20)
                } else {
                    Button { store.toggle(c) } label: {
                        Label(c.isRunning ? "Stop" : "Start", systemImage: c.isRunning ? "stop.fill" : "play.fill")
                    }
                    .help(c.isRunning ? "Stop the container" : "Start the container")
                    Button { store.run(.restart, [c.id]) } label: {
                        Label("Restart", systemImage: "arrow.clockwise")
                    }
                    .disabled(!c.isRunning)
                    .help("Restart the container")
                }
                if let port = c.firstPublishedPort {
                    Button { Browser.open(port: port) } label: { Label("Open in Browser", systemImage: "safari") }
                        .help("Open localhost:\(port) in the browser")
                }
            }
            .modifier(PanelControlStyle(size: .regular))
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 10)
    }
}
