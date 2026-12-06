import SwiftUI
import CoveKit

/// Main window: source-list sidebar plus the selected Docker screen (or a VM-state placeholder).
struct ContentView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            // No List selection: the system highlight ignores the app tint. Rows draw their own
            // lime selection instead (⌘1–⌘4 and the arrow keys still switch screens).
            List {
                Section("Docker") {
                    ForEach(SidebarItem.docker) { item in
                        SidebarRow(item: item, isSelected: (model.selection ?? .containers) == item) {
                            model.selection = item
                        }
                    }
                }
                Section("Kubernetes") {
                    SidebarRow(item: .kubernetes, isSelected: model.selection == .kubernetes) {
                        model.selection = .kubernetes
                    }
                }
            }
            .focusable()
            .focusEffectDisabled()
            .onKeyPress(.downArrow) { moveSelection(1); return .handled }
            .onKeyPress(.upArrow) { moveSelection(-1); return .handled }
            .listStyle(.sidebar)
            .profilePager()
            .safeAreaInset(edge: .bottom, spacing: 0) { SidebarFooter() }
            .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 300)
        } detail: {
            detail
                .navigationTitle(model.selection?.title ?? "Cove")
                // One toolbar for every screen, outside the part rebuilt on a profile switch,
                // so it is not torn down and re-added mid-swipe.
                .toolbar { VMToolbarItems() }
        }
        .alert("Something went wrong", isPresented: errorPresented) {
            if model.offerForceStop {
                Button("Force Stop", role: .destructive) { model.stop(force: true) }
            }
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.lastError ?? "")
        }
        .sheet(isPresented: $model.showNewProfile) { NewProfileSheet() }
        .sheet(isPresented: $model.showEditProfile) { EditProfileSheet() }
        .sheet(isPresented: $model.showOnboarding) {
            OnboardingView { hasCompletedOnboarding = true; model.showOnboarding = false }
        }
        // First launch: show the welcome cards once Colima has been checked. Someone who
        // already has a profile skips them; they stay under Help › Welcome to Cove….
        .onChange(of: model.vmState) { _, state in
            guard !hasCompletedOnboarding, state != .unknown else { return }
            if model.profiles.isEmpty { model.showOnboarding = true } else { hasCompletedOnboarding = true }
        }
        .confirmationDialog("Delete profile \u{201C}\(ColimaProfile.displayName(for: model.pendingDelete ?? ""))\u{201D}?",
                            isPresented: deletePresented, titleVisibility: .visible) {
            Button(deletingRunning ? "Stop and Delete Profile" : "Delete Profile", role: .destructive) {
                model.confirmDelete()
            }
            Button("Delete Profile and Its Data", role: .destructive) { model.confirmDelete(data: true) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(deleteMessage)
        }
    }

    /// The profile awaiting delete confirmation is the selected one and its VM is up.
    private var deletingRunning: Bool {
        model.pendingDelete == model.selectedProfile && (model.vmState == .running || model.vmState == .stuck)
    }

    private var deleteMessage: String {
        var lines: [String] = []
        if deletingRunning { lines.append("The VM is running. Cove stops it first.") }
        lines.append("Delete Profile removes the VM and its settings. Its images, containers and volumes are kept "
                     + "and come back if you create a profile with the same name.")
        lines.append("Delete Profile and Its Data removes those too.")
        if model.profiles.count == 1 { lines.append("This is your only profile.") }
        lines.append("This cannot be undone.")
        return lines.joined(separator: "\n\n")
    }

    /// A profile switch between a running and a stopped VM cross-fades the screen.
    private var detail: some View {
        ZStack { detailContent }
            .animation(.easeInOut(duration: 0.2), value: model.docker == nil)
    }

    @ViewBuilder
    private var detailContent: some View {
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
                // Say why the screen is empty, in the same place the screens show their counts.
                .navigationSubtitle(unavailableSubtitle)
        }
    }

    private func moveSelection(_ step: Int) {
        let all = SidebarItem.allCases
        let i = all.firstIndex(of: model.selection ?? .containers) ?? 0
        model.selection = all[max(0, min(all.count - 1, i + step))]
    }

    private var unavailableSubtitle: String {
        model.vmState == .notInstalled ? model.vmState.label : "\(model.selectedProfileTitle) · \(model.vmState.label)"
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
