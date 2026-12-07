import SwiftUI
import CoveKit

/// Menu bar icon: the app's llama as a template image, so it follows light, dark and tinted
/// menu bars. Filled when the VM runs, an outline when it is stopped, an outline with a dot
/// while it starts or stops, a warning triangle when it is stuck.
struct MenuBarLabel: View {
    let state: VMState

    var body: some View {
        switch state {
        case .stuck: Image(systemName: "exclamationmark.triangle")
        case .running: Image(nsImage: MenuBarGlyph.image(.running))
        case .starting, .stopping: Image(nsImage: MenuBarGlyph.image(.busy))
        case .stopped, .unknown, .notInstalled: Image(nsImage: MenuBarGlyph.image(.idle))
        }
    }
}

@MainActor
enum MenuBarGlyph {
    enum State { case running, busy, idle }
    private static var cache: [State: NSImage] = [:]

    static func image(_ state: State) -> NSImage {
        if let hit = cache[state] { return hit }
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: true) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let llama = LlamaShape().path(in: CGRect(x: 2, y: 0.5, width: 13, height: 17)).cgPath
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.setStrokeColor(NSColor.black.cgColor)
            switch state {
            case .running:
                ctx.addPath(llama)
                ctx.fillPath(using: .evenOdd)
            case .busy, .idle:
                ctx.setLineWidth(1.25)
                ctx.setLineJoin(.round)
                ctx.addPath(llama)
                ctx.strokePath()
                if state == .busy {
                    ctx.fillEllipse(in: CGRect(x: 13, y: 12.5, width: 5, height: 5))
                }
            }
            return true
        }
        image.isTemplate = true
        cache[state] = image
        return image
    }
}

/// The menu bar extra's native menu: the profile and its VM actions, the profiles, the
/// containers (each with its own submenu), then Open Cove, Settings and Quit.
struct MenuBarMenu: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    let store: MenuBarContainers

    /// More than this and the list ends with "Show All in Cove…".
    private static let maxContainers = 10

    var body: some View {
        @Bindable var model = model
        let title = model.selectedProfileTitle
        Button {} label: {
            Label {
                Text("\(title) — \(model.vmState.label)")
            } icon: {
                Image(nsImage: ProfileAvatarImage.make(model.selectedProfile,
                                                       status: model.avatarStatus(for: model.selectedProfile)))
            }
        }
        .disabled(true)

        vmActions(title)

        Menu("Profiles") {
            Picker("Profiles", selection: $model.selectedProfile) {
                ForEach(model.profileNames, id: \.self) { name in
                    Label {
                        Text(ColimaProfile.displayName(for: name))
                    } icon: {
                        Image(nsImage: ProfileAvatarImage.make(name, status: model.avatarStatus(for: name)))
                    }
                    .tag(name)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        }
        .disabled(model.vmState.isBusy)
        Button("New Profile…") {
            showMain()
            model.showNewProfile = true
        }
        .keyboardShortcut("n", modifiers: [.command, .shift])

        Divider()
        containers

        Divider()
        Button("Open Cove") { showMain() }
            .keyboardShortcut("o")
        SettingsLink { Text("Settings…") }
            .keyboardShortcut(",")
        CheckForUpdatesButton()
        Divider()
        Button("Quit Cove") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }

    @ViewBuilder private func vmActions(_ title: String) -> some View {
        switch model.vmState {
        case .stopped:
            Button("Start \(title)") { model.start() }
        case .running:
            Button("Stop \(title)") { model.stop() }
            Button("Restart \(title)") { model.restart() }
        case .stuck:
            Button("Force Stop \(title)") { model.stop(force: true) }
        case .starting:
            Button("Starting \(title)…") {}.disabled(true)
        case .stopping:
            Button("Stopping \(title)…") {}.disabled(true)
        case .unknown, .notInstalled:
            EmptyView()
        }
    }

    @ViewBuilder private var containers: some View {
        Section("Containers") {
            if model.docker == nil {
                Text(model.vmState == .notInstalled ? "Colima is not installed" : "Colima is not running")
            } else if store.containers.isEmpty {
                Text(store.error ?? "No containers")
            } else {
                ForEach(store.containers.prefix(Self.maxContainers)) { c in
                    containerMenu(c)
                }
                if store.containers.count > Self.maxContainers {
                    Button("Show All in Cove…") {
                        model.selection = .containers
                        showMain()
                    }
                }
            }
        }
    }

    private func containerMenu(_ c: ContainerSummary) -> some View {
        Menu {
            if c.state == "running" {
                Button("Stop") { store.act(model) { try await $0.stopContainer(id: c.id) } }
                Button("Restart") { store.act(model) { try await $0.restartContainer(id: c.id) } }
            } else {
                Button("Start") { store.act(model) { try await $0.startContainer(id: c.id) } }
            }
            if let port = c.firstPublishedPort, c.state == "running" {
                Button("Open in Browser") {
                    if let url = URL(string: "http://localhost:\(port)") { NSWorkspace.shared.open(url) }
                }
            }
            Divider()
            Button("Copy ID") { Clipboard.copy(c.id) }
        } label: {
            Label {
                Text(c.displayName)
            } icon: {
                Image(systemName: c.state == "running" ? "circle.fill" : "circle")
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(stateColor(c.state))
            }
        }
    }

    /// The app's one status colour: theme lime running, amber paused, grey otherwise.
    private func stateColor(_ state: String) -> Color {
        switch state {
        case "running": Brand.running
        case "paused", "restarting": Brand.statusWarning
        default: .gray
        }
    }

    private func showMain() {
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
    }
}

/// Containers for the menu bar menu. A menu cannot run a task while it is open, so this polls
/// in the background (every 5 s, only while Docker is reachable) and the menu shows the latest.
/// Running containers first, then the rest, each by name.
@MainActor @Observable
final class MenuBarContainers {
    private(set) var containers: [ContainerSummary] = []
    private(set) var error: String?
    private var task: Task<Void, Never>?

    func start(_ model: AppModel) {
        guard task == nil else { return }
        task = Task { [weak self, weak model] in
            while !Task.isCancelled {
                guard let self, let model else { return }
                await self.load(model)
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    func load(_ model: AppModel) async {
        guard let docker = model.docker else {
            containers = []; error = nil
            return
        }
        do {
            let all = try await docker.listContainers(all: true)
            containers = all.filter { !$0.isKubernetesManaged }.sorted {
                ($0.state == "running" ? 0 : 1, $0.displayName) < ($1.state == "running" ? 0 : 1, $1.displayName)
            }
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    func act(_ model: AppModel, _ work: @escaping (any DockerAPI) async throws -> Void) {
        guard let docker = model.docker else { return }
        Task {
            do { try await work(docker) } catch { self.error = error.localizedDescription }
            await load(model)
        }
    }
}
