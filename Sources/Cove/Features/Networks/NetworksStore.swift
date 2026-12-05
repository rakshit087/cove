import SwiftUI
import CoveKit

struct NetworkRow: Identifiable, Hashable {
    let id: String
    let name: String
    let driver: String
    let scope: String
    let subnet: String
    let gateway: String
    let isInternal: Bool
    let isBuiltIn: Bool

    init(_ n: DockerNetwork) {
        id = n.id
        name = n.name
        driver = n.driver ?? ""
        scope = n.scope ?? ""
        let cfg = n.ipam?.config?.first
        subnet = cfg?.subnet ?? ""
        gateway = cfg?.gateway ?? ""
        isInternal = n.isInternal ?? false
        isBuiltIn = n.isBuiltIn
    }

    /// Sortable form of `isInternal` (Bool is not Comparable).
    var internalSort: Int { isInternal ? 1 : 0 }
}

@MainActor
@Observable
final class NetworksStore {
    let docker: any DockerAPI
    private(set) var networks: [NetworkRow] = []
    private(set) var hasLoaded = false
    /// Why the first load failed; the screen shows it with a Try Again button.
    private(set) var loadError: String?
    var errorMessage: String?

    init(docker: any DockerAPI) { self.docker = docker }

    func load() async {
        do {
            networks = try await docker.listNetworks().map(NetworkRow.init)
            hasLoaded = true
            loadError = nil
        } catch is CancellationError {
        } catch {
            // Only a failed first load is shown; later refresh failures keep the last list.
            if !hasLoaded { loadError = error.friendlyMessage }
        }
    }

    static func isValidName(_ name: String) -> Bool {
        name.range(of: "^[a-zA-Z0-9][a-zA-Z0-9_.-]*$", options: .regularExpression) != nil
    }

    func create(name: String) async throws {
        try await docker.createNetwork(name: name)
        await load()
    }

    func delete(_ rows: [NetworkRow]) async {
        var failures: [String] = []
        for row in rows where !row.isBuiltIn {
            do { try await docker.removeNetwork(id: row.id) }
            catch { failures.append("“\(row.name)”: \(error.friendlyMessage)") }
        }
        await load()
        if !failures.isEmpty { errorMessage = failures.joined(separator: "\n\n") }
    }
}
