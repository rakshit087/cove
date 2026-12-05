import SwiftUI
import CoveKit

struct VolumeRow: Identifiable, Hashable {
    var id: String { name }
    let name: String
    let driver: String
    let project: String
    let created: Date
    let hasCreated: Bool
    let mountpoint: String

    init(_ v: DockerVolume) {
        name = v.name
        driver = v.driver
        project = v.labels?["com.docker.compose.project"] ?? ""
        let date = v.createdAt.flatMap(VolumeRow.parse)
        created = date ?? .distantPast
        hasCreated = date != nil
        mountpoint = v.mountpoint
    }

    private static func parse(_ s: String) -> Date? {
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return withFraction.date(from: s) ?? ISO8601DateFormatter().date(from: s)
    }
}

@MainActor
@Observable
final class VolumesStore {
    let docker: any DockerAPI
    private(set) var volumes: [VolumeRow] = []
    private(set) var hasLoaded = false
    /// Why the first load failed; the screen shows it with a Try Again button.
    private(set) var loadError: String?
    var errorMessage: String?

    init(docker: any DockerAPI) { self.docker = docker }

    func load() async {
        do {
            volumes = try await docker.listVolumes().map(VolumeRow.init)
            hasLoaded = true
            loadError = nil
        } catch is CancellationError {
        } catch {
            // Only a failed first load is shown; later refresh failures keep the last list.
            if !hasLoaded { loadError = error.friendlyMessage }
        }
    }

    /// Valid Docker volume name.
    static func isValidName(_ name: String) -> Bool {
        name.range(of: "^[a-zA-Z0-9][a-zA-Z0-9_.-]*$", options: .regularExpression) != nil
    }

    func create(name: String) async throws {
        _ = try await docker.createVolume(name: name)
        await load()
    }

    func delete(_ names: [String]) async {
        var failures: [String] = []
        for name in names {
            do { try await docker.removeVolume(name: name, force: false) }
            catch { failures.append("“\(name)”: \(error.friendlyMessage)") }
        }
        await load()
        if !failures.isEmpty { errorMessage = failures.joined(separator: "\n\n") }
    }
}
