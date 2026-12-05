import SwiftUI
import CoveKit

/// Main window: source-list sidebar plus the selected Docker screen (or a VM-state placeholder).
struct ContentView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            List(selection: $model.selection) {
                Section("Docker") {
                    ForEach(SidebarItem.docker) { item in
                        Label(item.title, systemImage: item.symbol).tag(item)
                    }
                }
                Section("Kubernetes") {
                    Label(SidebarItem.kubernetes.title, systemImage: SidebarItem.kubernetes.symbol)
                        .tag(SidebarItem.kubernetes)
                }
            }
            .listStyle(.sidebar)
            .safeAreaInset(edge: .bottom, spacing: 0) { SidebarFooter() }
            .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 300)
        } detail: {
            detail
                .navigationTitle(model.selection?.title ?? "Cove")
        }
        .alert("Something went wrong", isPresented: errorPresented) {
            if model.offerForceStop {
                Button("Force Stop", role: .destructive) { model.stop(force: true) }
            }
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.lastError ?? "")
        }
        .confirmationDialog("Delete profile \u{201C}\(model.pendingDelete ?? "")\u{201D}?",
                            isPresented: deletePresented, titleVisibility: .visible) {
            Button("Delete Profile", role: .destructive) { model.confirmDelete() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes the VM with all its containers, images and volumes. This cannot be undone.")
        }
    }

    @ViewBuilder
    private var detail: some View {
        if let docker = model.docker {
            Group {
                switch model.selection ?? .containers {
                case .containers: ContainersView(docker: docker)
                case .images: ImagesView(docker: docker)
                case .volumes: VolumesView(docker: docker)
                case .networks: NetworksView(docker: docker)
                case .kubernetes:
                    KubernetesView(colima: model.colima, profile: model.selectedProfile,
                                   kube: model.makeKubernetes(model.selectedProfile))
                }
            }
            // Fresh screen state when the profile (and so the socket) changes.
            .id(ObjectIdentifier(docker as AnyObject))
        } else {
            VMUnavailableView()
                .toolbar { VMToolbarItems() }
        }
    }

    private var errorPresented: Binding<Bool> {
        Binding(get: { model.lastError != nil },
                set: { if !$0 { model.lastError = nil; model.offerForceStop = false } })
    }

    private var deletePresented: Binding<Bool> {
        Binding(get: { model.pendingDelete != nil },
                set: { if !$0 { model.pendingDelete = nil } })
    }
}

#Preview {
    ContentView()
        .environment(AppModel.preview())
        .frame(width: 900, height: 560)
}
