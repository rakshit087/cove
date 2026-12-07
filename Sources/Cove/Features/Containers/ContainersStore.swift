import Foundation
import Observation
import CoveKit

enum ContainerAction: String {
    case start, stop, restart, remove
}

struct DeleteRequest: Identifiable, Equatable {
    let id = UUID()
    var ids: [String]
    var title: String
}

@MainActor
@Observable
final class ContainersStore {
    let docker: any DockerAPI

    private(set) var containers: [ContainerSummary] = []
    private(set) var hasLoaded = false
    /// Why the first load failed; the list shows it with a Try Again button.
    private(set) var loadError: String?
    /// Container ids with an action in flight.
    private(set) var busy: Set<String> = []

    var query = ""
    var showStopped = true
    var sort: ContainerSort = .name
    var selection: String?
    var collapsedProjects: Set<String> = []
    var pendingDelete: DeleteRequest?
    var errorMessage: String?

    @ObservationIgnored private var refreshTask: Task<Void, Never>?

    init(docker: any DockerAPI) { self.docker = docker }

    var layout: ContainerLayout {
        ContainerListLogic.layout(containers, query: query, showStopped: showStopped, sort: sort)
    }

    /// Selection ids for group rows start with this, so they never clash with container ids.
    static let groupSelectionPrefix = "group:"
    static func isGroupSelection(_ id: String) -> Bool { id.hasPrefix(groupSelectionPrefix) }
    static func groupSelection(_ key: String) -> String { groupSelectionPrefix + key }

    func container(id: String?) -> ContainerSummary? {
        guard let id else { return nil }
        return containers.first { $0.id == id }
    }

    // MARK: Loading

    func refresh() async {
        do {
            // Kubernetes recreates its own containers (k8s_…), so they are left to the Kubernetes
            // screen: stopping or deleting them here would only make them come back.
            containers = try await docker.listContainers(all: true).filter { !$0.isKubernetesManaged }
            hasLoaded = true
            loadError = nil
            if let s = selection, !Self.isGroupSelection(s), !containers.contains(where: { $0.id == s }) { selection = nil }
        } catch is CancellationError {
        } catch DockerError.socketUnavailable {
            // The VM is going away; the shell switches to its stopped state. No alert.
            hasLoaded = true
        } catch {
            // Only a failed first load is shown; background refresh failures keep the last list.
            if !hasLoaded { loadError = error.friendlyMessage }
        }
    }

    /// Initial load, then live updates from docker events. Falls back to polling when the stream fails.
    func run() async {
        await refresh()
        while !Task.isCancelled {
            do {
                for try await event in docker.events() where event.type == "container" {
                    scheduleRefresh()
                }
            } catch is CancellationError {
                return
            } catch {}
            if Task.isCancelled { return }
            // Stream failed or ended: poll for a while, then retry the stream.
            for _ in 0..<10 {
                try? await Task.sleep(for: .seconds(3))
                if Task.isCancelled { return }
                await refresh()
            }
        }
    }

    /// Debounced refresh (~300ms) for bursts of events.
    private func scheduleRefresh() {
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            if Task.isCancelled { return }
            await self?.refresh()
        }
    }

    // MARK: Actions

    func perform(_ action: ContainerAction, on ids: [String]) async {
        let ids = ids.filter { !busy.contains($0) }
        guard !ids.isEmpty else { return }
        busy.formUnion(ids)
        let docker = docker
        let errors = await withTaskGroup(of: String?.self) { group in
            for id in ids {
                group.addTask {
                    do {
                        switch action {
                        case .start: try await docker.startContainer(id: id)
                        case .stop: try await docker.stopContainer(id: id)
                        case .restart: try await docker.restartContainer(id: id)
                        case .remove: try await docker.removeContainer(id: id, force: true)
                        }
                        return nil
                    } catch { return error.localizedDescription }
                }
            }
            var out: [String] = []
            for await e in group { if let e { out.append(e) } }
            return out
        }
        busy.subtract(ids)
        if let first = errors.first {
            errorMessage = errors.count > 1 ? "\(first) (+\(errors.count - 1) more)" : first
        }
        await refresh()
    }

    func run(_ action: ContainerAction, _ ids: [String]) {
        Task { await perform(action, on: ids) }
    }

    func toggle(_ c: ContainerSummary) {
        run(c.isRunning ? .stop : .start, [c.id])
    }

    func confirmDelete(_ list: [ContainerSummary]) {
        guard !list.isEmpty else { return }
        pendingDelete = DeleteRequest(ids: list.map(\.id),
                                      title: list.count == 1 ? "Delete \(list[0].displayName)?" : "Delete \(list.count) containers?")
    }

    func deleteNow(_ list: [ContainerSummary]) { run(.remove, list.map(\.id)) }

    func startAll(_ list: [ContainerSummary]) { run(.start, list.filter { !$0.isRunning }.map(\.id)) }
    func stopAll(_ list: [ContainerSummary]) { run(.stop, list.filter(\.isRunning).map(\.id)) }
    func restartAll(_ list: [ContainerSummary]) { run(.restart, list.map(\.id)) }
}
