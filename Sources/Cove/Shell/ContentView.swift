import SwiftUI
import CoveKit

/// PLACEHOLDER: replaced by the app shell work item (sidebar, toolbar, VM state, profile picker).
struct ContentView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            List(SidebarItem.allCases, selection: $model.selection) { item in
                Label(item.title, systemImage: item.symbol).tag(item)
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 200)
        } detail: {
            if let docker = model.docker {
                switch model.selection ?? .containers {
                case .containers: ContainersView(docker: docker)
                case .images: ImagesView(docker: docker)
                case .volumes: VolumesView(docker: docker)
                case .networks: NetworksView(docker: docker)
                }
            } else {
                ContentUnavailableView("Colima is not running", systemImage: "power",
                                       description: Text("Start the VM to see containers."))
            }
        }
    }
}
