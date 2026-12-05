import SwiftUI
import CoveKit

/// Sidebar destinations. Order here is sidebar order.
enum SidebarItem: String, CaseIterable, Identifiable, Hashable {
    case containers, images, volumes, networks, kubernetes
    var id: String { rawValue }
    /// Items in the sidebar's Docker section.
    static let docker: [SidebarItem] = [.containers, .images, .volumes, .networks]
    var title: String { self == .kubernetes ? "Cluster" : rawValue.capitalized }
    var symbol: String {
        switch self {
        case .containers: "shippingbox"
        case .images: "square.stack.3d.up"
        case .volumes: "externaldrive"
        case .networks: "network"
        case .kubernetes: "helm"
        }
    }
}

/// App-wide state: Colima profiles, the selected profile, VM state, and the Docker client for it.
/// Owned by the app shell; feature screens read `docker` from here.
///
/// Colima has no event stream, so `startPolling()` polls `colima list` every few seconds and
/// derives `vmState` for the selected profile.
@MainActor
@Observable
final class AppModel {
    let colima: any ColimaControlling
    /// Builds a Docker client for a socket path. Swappable for previews/tests.
    let makeDocker: (String) -> any DockerAPI
    /// Builds a Kubernetes client for a profile (its `colima[-profile]` kubectl context).
    var makeKubernetes: (String) -> any KubernetesAPI = { KubectlClient(colimaProfile: $0) }

    var profiles: [ColimaProfile] = []
    var selectedProfile: String = "default" {
        didSet {
            guard selectedProfile != oldValue else { return }
            resetDocker()
            startLog = []
            Task { await refresh() }
        }
    }
    var vmState: VMState = .unknown
    var selection: SidebarItem? = .containers
    /// nil when the selected profile's VM is not running.
    var docker: (any DockerAPI)?
    var lastError: String?

    /// Lines emitted by `colima start` / `restart`, shown while the VM is starting.
    var startLog: [String] = []
    /// When set, the error alert offers a Force Stop button.
    var offerForceStop = false
    /// Profile name awaiting delete confirmation.
    var pendingDelete: String?

    /// Seconds a running profile may fail pings before it is reported as stuck.
    static let stuckThreshold: TimeInterval = 20
    static let pollInterval: Duration = .seconds(3)

    private var socketPath: String?
    private var pingFailingSince: Date?
    /// A user-initiated lifecycle action in flight; wins over the polled state.
    private var transition: VMState?
    private var pollTask: Task<Void, Never>?

    init(colima: any ColimaControlling, makeDocker: @escaping (String) -> any DockerAPI) {
        self.colima = colima
        self.makeDocker = makeDocker
    }

    static func live() -> AppModel {
        let model: AppModel
        let env = ProcessInfo.processInfo.environment
        if env["COVE_MOCK"] == "1" {
            model = .preview()
        } else if let socket = env["COVE_DEV_DOCKER_SOCKET"], !socket.isEmpty {
            // Dev mode: fake Colima profile, real Docker daemon at `socket` (e.g. OrbStack's).
            // Lets the screens run against a real engine when colima is not installed.
            let colima = MockColima(profiles: [ColimaProfile(name: "default", status: "Running", arch: "aarch64",
                                                             cpus: 4, memory: 8 << 30, disk: 100 << 30, runtime: "docker")])
            model = AppModel(colima: colima, makeDocker: { _ in DockerClient(socketPath: socket) })
        } else {
            model = AppModel(colima: ColimaCLI(), makeDocker: { DockerClient(socketPath: $0) })
        }
        // Dev aid: open on a given screen, e.g. COVE_SCREEN=kubernetes.
        if let screen = env["COVE_SCREEN"], let item = SidebarItem(rawValue: screen) { model.selection = item }
        model.startPolling()
        return model
    }

    static func preview() -> AppModel {
        let mock = MockDocker()
        let kube = MockKubernetes()
        // COVE_MOCK_K8S=off starts with Kubernetes off, to see the turn-on flow.
        let k8sOn = ProcessInfo.processInfo.environment["COVE_MOCK_K8S"] != "off"
        let m = AppModel(colima: MockColima(kubernetesProfiles: k8sOn ? ["default"] : []), makeDocker: { _ in mock })
        m.makeKubernetes = { _ in kube }
        m.profiles = MockColima.sampleProfiles
        m.vmState = .running
        m.docker = mock
        return m
    }

    /// The selected profile's entry from the last poll, if it exists.
    var currentProfile: ColimaProfile? { profiles.first { $0.name == selectedProfile } }

    // MARK: Polling

    func startPolling() {
        guard pollTask == nil else { return }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                try? await Task.sleep(for: AppModel.pollInterval)
            }
        }
    }

    func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }

    /// One poll: update `profiles`, derive `vmState`, and keep `docker` in sync.
    func refresh() async {
        guard colima.binaryPath() != nil else {
            profiles = []
            resetDocker()
            vmState = .notInstalled
            return
        }
        do {
            profiles = try await colima.listProfiles()
        } catch ColimaError.binaryNotFound {
            profiles = []
            resetDocker()
            vmState = .notInstalled
            return
        } catch {
            // Transient CLI failure: keep the last known state.
            if vmState == .notInstalled { vmState = .unknown }
            return
        }

        if !profiles.isEmpty, currentProfile == nil, transition == nil {
            selectedProfile = profiles[0].name
            return  // didSet triggers another refresh
        }

        if let transition {
            vmState = transition
            return
        }

        guard let profile = currentProfile else {
            // No profiles yet: the selected one will be created on first start.
            resetDocker()
            vmState = .stopped
            return
        }

        if profile.status?.lowercased() == "broken" {
            resetDocker()
            vmState = .stuck
            return
        }
        guard profile.isRunning else {
            resetDocker()
            vmState = .stopped
            return
        }

        await connectDocker(profile: profile.name)
    }

    /// Resolve the socket for a running profile, (re)build the client only when the path changes, and ping it.
    private func connectDocker(profile: String) async {
        var path = socketPath
        if path == nil {
            if let status = try? await colima.status(profile: profile), let sock = status.dockerSocket, !sock.isEmpty {
                path = sock.hasPrefix("unix://") ? String(sock.dropFirst("unix://".count)) : sock
            } else {
                path = colima.dockerSocketPath(profile: profile)
            }
        }
        guard transition == nil, profile == selectedProfile, let path else { return }
        if path != socketPath || docker == nil {
            socketPath = path
            docker = makeDocker(path)
        }
        guard let client = docker else { return }
        let ok = (try? await client.ping()) ?? false
        guard transition == nil, profile == selectedProfile else { return }
        if ok {
            pingFailingSince = nil
            vmState = .running
        } else {
            let since = pingFailingSince ?? Date()
            pingFailingSince = since
            vmState = Date().timeIntervalSince(since) > Self.stuckThreshold ? .stuck : .running
        }
    }

    private func resetDocker() {
        docker = nil
        socketPath = nil
        pingFailingSince = nil
    }

    // MARK: Actions

    func start() {
        guard transition == nil else { return }
        let profile = selectedProfile
        begin(.starting)
        startLog = []
        Task {
            do {
                for try await line in colima.start(profile: profile, options: ColimaStartOptions()) {
                    startLog.append(line)
                }
            } catch {
                report(error)
            }
            await end()
        }
    }

    func stop(force: Bool = false) {
        guard transition == nil else { return }
        let profile = selectedProfile
        begin(.stopping)
        Task {
            do {
                try await colima.stop(profile: profile, force: force)
            } catch {
                report(error, offerForceStop: !force)
            }
            await end()
        }
    }

    func restart() {
        guard transition == nil else { return }
        let profile = selectedProfile
        begin(.starting)
        startLog = ["Restarting \(profile)…"]
        Task {
            do {
                try await colima.restart(profile: profile)
            } catch {
                report(error)
            }
            await end()
        }
    }

    func requestDelete() { pendingDelete = selectedProfile }

    func confirmDelete() {
        guard let profile = pendingDelete else { return }
        pendingDelete = nil
        guard transition == nil else { return }
        begin(.stopping)
        Task {
            do {
                try await colima.delete(profile: profile)
            } catch {
                report(error)
            }
            await end()
        }
    }

    private func begin(_ state: VMState) {
        transition = state
        vmState = state
        resetDocker()
    }

    private func end() async {
        transition = nil
        await refresh()
    }

    private func report(_ error: Error, offerForceStop: Bool = false) {
        lastError = error.localizedDescription
        self.offerForceStop = offerForceStop
    }
}
