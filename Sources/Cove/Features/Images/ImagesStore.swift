import SwiftUI
import CoveKit

/// One table row; derived from an `ImageSummary` with display-friendly, sortable fields.
struct ImageRow: Identifiable, Hashable {
    let id: String
    let repository: String
    let tag: String
    let shortID: String
    let created: Int64
    let size: Int64
    let inUse: Int
    let isDangling: Bool
    /// "repo:tag" or the short ID for untagged images.
    let reference: String

    init(_ image: ImageSummary) {
        id = image.id
        shortID = image.shortID
        created = image.created
        size = image.size
        inUse = max(image.containers ?? 0, 0)
        let primary = image.primaryTag
        isDangling = primary == "<none>"
        if isDangling {
            repository = "<none>"; tag = "<none>"; reference = image.shortID
        } else {
            // Split on the last ":" that comes after the last "/" (so registry ports survive).
            let lastSlash = primary.lastIndex(of: "/") ?? primary.startIndex
            if let colon = primary[lastSlash...].lastIndex(of: ":") {
                repository = String(primary[..<colon]); tag = String(primary[primary.index(after: colon)...])
            } else {
                repository = primary; tag = "latest"
            }
            reference = primary
        }
    }
}

@MainActor
@Observable
final class ImagesStore {
    let docker: any DockerAPI
    private(set) var images: [ImageRow] = []
    private(set) var hasLoaded = false
    /// Why the first load failed; the screen shows it with a Try Again button.
    private(set) var loadError: String?
    var errorMessage: String?

    init(docker: any DockerAPI) { self.docker = docker }

    func load() async {
        do {
            images = try await docker.listImages().map(ImageRow.init)
            hasLoaded = true
            loadError = nil
        } catch is CancellationError {
        } catch {
            // Only a failed first load is shown; later refresh failures keep the last list.
            if !hasLoaded { loadError = error.friendlyMessage }
        }
    }

    func delete(_ ids: [String], force: Bool) async {
        var failures: [String] = []
        for id in ids {
            do { try await docker.removeImage(id: id, force: force) }
            catch { failures.append("“\(displayName(id))”: \(error.friendlyMessage)") }
        }
        await load()
        if !failures.isEmpty { errorMessage = failures.joined(separator: "\n\n") }
    }

    /// Name for messages, like the other screens use: the tag, or the short ID when untagged.
    private func displayName(_ id: String) -> String {
        guard let row = images.first(where: { $0.id == id }) else { return id }
        return row.isDangling ? row.shortID : row.reference
    }
}
