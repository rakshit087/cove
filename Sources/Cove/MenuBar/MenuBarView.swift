import SwiftUI
import CoveKit

/// Menu bar icon: a monitor holding Colima's crates; the crates follow the VM state.
struct MenuBarLabel: View {
    let state: VMState

    var body: some View {
        switch state {
        case .stuck: Image(systemName: "exclamationmark.triangle")
        case .running: Image(nsImage: AppIconArt.menuBarGlyph(for: .running))
        case .starting, .stopping: Image(nsImage: AppIconArt.menuBarGlyph(for: .busy))
        case .stopped, .unknown, .notInstalled: Image(nsImage: AppIconArt.menuBarGlyph(for: .idle))
        }
    }
}

/// Content of the `.window`-style menu bar extra.
struct MenuBarView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    @State private var containers: [ContainerSummary] = []
    @State private var containerError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(12)
            Divider()
            containerList
            Divider()
            footer
                .padding(8)
        }
        .frame(width: 320)
        // Refreshes on open and while the popover stays open.
        .task(id: model.docker.map { ObjectIdentifier($0 as AnyObject) }) {
            while !Task.isCancelled {
                await loadContainers()
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(model.selectedProfileTitle).font(.headline)
                HStack(spacing: 5) {
                    ColorDot(color: model.vmState.tint, size: 7)
                    Text(model.vmState.label).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            controls
        }
    }

    @ViewBuilder
    private var controls: some View {
        switch model.vmState {
        case .stopped:
            Button { model.start() } label: { Label("Start", systemImage: "play.fill") }
                .help("Start the Colima VM")
        case .running:
            ControlGroup {
                Button { model.restart() } label: { Label("Restart", systemImage: "arrow.clockwise") }
                    .help("Restart the Colima VM")
                Button { model.stop() } label: { Label("Stop", systemImage: "stop.fill") }
                    .help("Stop the Colima VM")
            }
            .labelStyle(.iconOnly)
            .fixedSize()
        case .stuck:
            Button(role: .destructive) { model.stop(force: true) } label: {
                Label("Force Stop", systemImage: "exclamationmark.octagon")
            }
            .help("Force stop the stuck VM")
        case .starting, .stopping:
            ProgressView().controlSize(.small)
        case .unknown, .notInstalled:
            EmptyView()
        }
    }

    // MARK: Containers

    @ViewBuilder
    private var containerList: some View {
        if model.docker == nil {
            Text(model.vmState == .notInstalled ? "Colima is not installed" : "Colima is not running")
                .font(.callout).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(16)
        } else if containers.isEmpty {
            Text(containerError ?? "No running containers")
                .font(.callout).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(16)
        } else {
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(containers) { container in
                        MenuBarContainerRow(container: container,
                                     onStop: { act { try await $0.stopContainer(id: container.id) } },
                                     onRestart: { act { try await $0.restartContainer(id: container.id) } })
                    }
                }
                .padding(.vertical, 4)
            }
            .frame(maxHeight: 280)
        }
    }

    // MARK: Footer

    private var footer: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                openWindow(id: "main")
                NSApp.activate(ignoringOtherApps: true)
            } label: {
                Label("Open Cove", systemImage: "macwindow")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            SettingsLink {
                Label("Settings…", systemImage: "gearshape")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .keyboardShortcut(",")
            Button {
                NSApp.terminate(nil)
            } label: {
                Label("Quit Cove", systemImage: "power")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .keyboardShortcut("q")
        }
        .buttonStyle(.borderless)
        .controlSize(.regular)
    }

    // MARK: Data

    private func loadContainers() async {
        guard let docker = model.docker else {
            containers = []
            containerError = nil
            return
        }
        do {
            containers = try await docker.listContainers(all: false)
            containerError = nil
        } catch {
            containerError = error.localizedDescription
        }
    }

    private func act(_ work: @escaping (any DockerAPI) async throws -> Void) {
        guard let docker = model.docker else { return }
        Task {
            do { try await work(docker) } catch { containerError = error.localizedDescription }
            await loadContainers()
        }
    }
}

private struct MenuBarContainerRow: View {
    let container: ContainerSummary
    let onStop: () -> Void
    let onRestart: () -> Void

    @State private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
            StatusDot(state: "running", size: 7)
            VStack(alignment: .leading, spacing: 1) {
                Text(container.displayName).lineLimit(1)
                Text(container.image).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            Button(action: onRestart) { Label("Restart", systemImage: "arrow.clockwise") }
                .help("Restart \(container.displayName)")
            Button(action: onStop) { Label("Stop", systemImage: "stop.fill") }
                .help("Stop \(container.displayName)")
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(hovering ? Color.primary.opacity(0.06) : .clear)
        .onHover { hovering = $0 }
    }
}

#Preview {
    MenuBarView()
        .environment(AppModel.preview())
}
