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
            // Switching away from a not-yet-created profile drops it.
            if selectedProfile != newProfileName { newProfileName = nil; newProfileOptions = nil }
            resetDocker()
            adoptKnownState()
            startLog = []
            Task { await refresh() }
        }
    }
    var vmState: VMState = .unknown
    /// Shows the New Profile sheet (sidebar swipe, profile menu, VM › New Profile…).
    var showNewProfile = false
    /// Shows the Edit Profile sheet for the selected profile.
    var showEditProfile = false
    /// Shows the welcome cards (first launch, Help › Welcome to Cove…, Settings).
    var showOnboarding = false
    /// A profile chosen in the New Profile sheet that Colima has not created yet.
    /// Colima creates it (and its VM) on the first Start.
    private(set) var newProfileName: String?
    /// Settings chosen for `newProfileName`, used by its first Start.
    private(set) var newProfileOptions: ColimaStartOptions?
    var selection: SidebarItem? = .containers
    /// Last subtitle each screen showed after a load. A screen rebuilt for another profile keeps
    /// showing it until its own first load, so the title bar does not blink empty mid-swipe.
    var lastSubtitles: [SidebarItem: String] = [:]
    /// nil when the selected profile's VM is not running.
    var docker: (any DockerAPI)?
    var lastError: String?

    /// Lines emitted by `colima start` / `restart`, shown while the VM is starting.
    var startLog: [String] = []
    /// The running start is the profile's first: it was not in `colima list`, so Colima
    /// creates the VM and downloads its image.
    private(set) var startIsFirst = false
    /// What the start is doing, from its log: only a first start downloads.
    var startProgress: StartProgress { StartProgress.read(startLog, firstStart: startIsFirst) }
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
        if let mock = env["COVE_MOCK"], !mock.isEmpty {
            model = .preview(scenario: mock)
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
        // Dev aid: open a profile sheet on launch, COVE_SHEET=new, edit or delete.
        switch env["COVE_SHEET"] {
        case "new": model.showNewProfile = true
        case "edit": model.showEditProfile = true
        case "delete": model.pendingDelete = model.selectedProfile
        default: break
        }
        DevSnapshot.scheduleIfRequested()
        ProfileAvatarSheet.writeIfRequested()
        model.startPolling()
        return model
    }

    /// In-memory model. `scenario` (from `COVE_MOCK`) picks a state to look at:
    /// `1` sample data, `empty` a running VM with no Docker objects, `stopped` the stopped
    /// "work" profile, `missing` Colima not installed, `starting` / `stopping` a VM part-way (`starting-new`: a first start, downloading)
    /// through that action (it never finishes).
    static func preview(scenario: String = "1") -> AppModel {
        let mock = scenario == "empty"
            ? MockDocker(containers: [], images: [], volumes: [], networks: [], logLines: [])
            : MockDocker()
        // COVE_MOCK_K8S=off starts with Kubernetes off, to see the turn-on flow.
        let k8sOn = ProcessInfo.processInfo.environment["COVE_MOCK_K8S"] != "off"
        let kube = MockKubernetes()
        let m = AppModel(colima: MockColima(installed: scenario != "missing", kubernetesProfiles: k8sOn ? ["default"] : []),
                         makeDocker: { _ in mock })
        m.makeKubernetes = { _ in kube }
        m.profiles = MockColima.sampleProfiles
        m.vmState = .running
        m.docker = mock
        if scenario == "stopped" { m.selectedProfile = "work" }
        if scenario == "starting" {
            m.begin(.starting)
            m.startLog = ["INFO[0000] starting colima", "INFO[0000] runtime: docker",
                          "INFO[0001] starting ...                                  context=vm"]
        }
        if scenario == "starting-new" {
            m.selectedProfile = "fresh"
            m.startIsFirst = true
            m.begin(.starting)
            m.startLog = ["INFO[0000] starting colima", "INFO[0000] runtime: docker",
                          "INFO[0001] creating and starting ...                     context=vm",
                          "INFO[0003] downloading disk image ...                    context=vm"]
        }
        if scenario == "stopping" { m.begin(.stopping) }
        return m
    }

    /// Known profiles, plus the selected one when it has not been created yet.
    var profileNames: [String] {
        var n = profiles.map(\.name)
        if !n.contains(selectedProfile) { n.insert(selectedProfile, at: 0) }
        return n
    }

    /// Colima profile names: letters, numbers, "-" and "_", starting with a letter or number.
    static func isValidProfileName(_ name: String) -> Bool {
        name.count <= 40 && name.range(of: "^[a-zA-Z0-9][a-zA-Z0-9_-]*$", options: .regularExpression) != nil
    }

    /// The name Colima gives a profile: it lowercases what it is given (`colima start Dev`
    /// creates and lists "dev"), so Cove uses the lowercase name from the start.
    static func colimaProfileName(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespaces).lowercased()
    }

    /// Selects `name` as a new profile with `options`. Nothing is created yet: the VM is made
    /// when the user starts it (or right away when `startNow`).
    func prepareNewProfile(_ name: String, options: ColimaStartOptions? = nil, startNow: Bool = false) {
        let name = Self.colimaProfileName(name)
        selectedProfile = name
        newProfileName = name
        newProfileOptions = options
        if startNow { start() }
    }

    /// The selected profile is waiting for its first Start.
    var isNewProfilePending: Bool { newProfileName != nil && newProfileName == selectedProfile && currentProfile == nil }

    /// Editing needs a created profile and no lifecycle action in flight.
    var canEditProfile: Bool {
        currentProfile != nil && !vmState.isBusy && vmState != .notInstalled && transition == nil
    }

    /// The selected profile's name as shown in the UI ("Default" for Colima's "default").
    var selectedProfileTitle: String { ColimaProfile.displayName(for: selectedProfile) }

    /// Index of the selected profile in `profileNames`.
    var selectedProfileIndex: Int { profileNames.firstIndex(of: selectedProfile) ?? 0 }

    /// Selects the profile at `index` (ignored when out of range or while a lifecycle action runs).
    @discardableResult
    func selectProfile(at index: Int) -> Bool {
        let names = profileNames
        guard names.indices.contains(index), !vmState.isBusy else { return false }
        selectedProfile = names[index]
        return true
    }

    /// Moves to the previous (`-1`) or next (`+1`) profile. No wrap-around.
    @discardableResult
    func selectAdjacentProfile(_ step: Int) -> Bool {
        selectProfile(at: selectedProfileIndex + step)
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

        if let pending = newProfileName,
           let created = profiles.first(where: { $0.name.caseInsensitiveCompare(pending) == .orderedSame }) {
            newProfileName = nil; newProfileOptions = nil
            // Follow the name Colima actually gave it, should it differ in case.
            if selectedProfile == pending, created.name != pending, transition == nil {
                selectedProfile = created.name
                return  // didSet triggers another refresh
            }
        }
        if !profiles.isEmpty, currentProfile == nil, transition == nil, selectedProfile != newProfileName {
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

    /// Switching profiles: take the new profile's state from the last poll right away, so the
    /// screen, toolbar, subtitle and llama go straight to it instead of showing the old profile's
    /// state for most of a second while `colima list` and `colima status` run (a stopped profile
    /// briefly read "Running", which flickered). A running one also connects to its usual socket
    /// at once. The refresh that follows confirms it.
    private func adoptKnownState() {
        guard transition == nil, let p = currentProfile else { return }
        if p.status?.lowercased() == "broken" { vmState = .stuck; return }
        guard p.isRunning else { vmState = .stopped; return }
        vmState = .running
        let path = colima.dockerSocketPath(profile: p.name)
        guard FileManager.default.fileExists(atPath: path) else { return }
        socketPath = path
        docker = makeDocker(path)
    }

    private func resetDocker() {
        docker = nil
        socketPath = nil
        pingFailingSince = nil
    }

    // MARK: Actions

    /// Starts the selected profile. Without `options`, a new profile uses the settings chosen
    /// for it and an existing one keeps its saved settings.
    func start(options: ColimaStartOptions? = nil) {
        guard transition == nil else { return }
        let profile = selectedProfile
        let options = options ?? (profile == newProfileName ? newProfileOptions : nil) ?? ColimaStartOptions()
        startIsFirst = currentProfile == nil
        begin(.starting)
        startLog = []
        Task {
            do {
                for try await line in colima.start(profile: profile, options: options) {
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
        startIsFirst = false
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

    /// Applies new settings to the selected profile. Colima reads them at start, so a running VM
    /// is stopped and started again; a stopped one is started. The caller confirms first.
    func applyProfileChanges(_ options: ColimaStartOptions) {
        guard transition == nil, currentProfile != nil else { return }
        let profile = selectedProfile
        let wasRunning = vmState == .running || vmState == .stuck
        begin(wasRunning ? .stopping : .starting)
        startLog = []
        Task {
            do {
                if wasRunning {
                    try await colima.stop(profile: profile, force: false)
                    transition = .starting
                    vmState = .starting
                }
                startLog = ["Starting \(ColimaProfile.displayName(for: profile)) with new settings…"]
                for try await line in colima.start(profile: profile, options: options) {
                    startLog.append(line)
                }
            } catch {
                report(error, offerForceStop: false)
            }
            await end()
        }
    }

    /// Deleting needs a created profile and no lifecycle action in flight. A running VM can be
    /// deleted too: the confirmation says it is stopped first.
    var canDeleteProfile: Bool {
        currentProfile != nil && !vmState.isBusy && vmState != .notInstalled && transition == nil
    }

    func requestDelete() {
        guard canDeleteProfile else { return }
        pendingDelete = selectedProfile
    }

    /// Deletes the profile awaiting confirmation. With `data`, its container data goes too.
    func confirmDelete(data: Bool = false) {
        guard let profile = pendingDelete else { return }
        pendingDelete = nil
        guard transition == nil else { return }
        begin(.stopping)
        Task {
            do {
                try await colima.delete(profile: profile, data: data)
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
