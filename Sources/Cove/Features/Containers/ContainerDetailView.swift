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
    @State private var tab: ContainerDetailTab = .info

    var body: some View {
        if let container {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    StatusDot(state: container.state)
                    Text(container.displayName).font(.headline).lineLimit(1)
                    Spacer()
                }
                .padding(.horizontal, 12).padding(.top, 10)
                Picker("Tab", selection: $tab) {
                    ForEach(ContainerDetailTab.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(10)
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
            ContentUnavailableView("No Container Selected", systemImage: "shippingbox",
                                   description: Text("Select a container to see its details."))
        }
    }
}
