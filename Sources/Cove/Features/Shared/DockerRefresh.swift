import SwiftUI
import CoveKit

/// Keeps a screen fresh: loads once, then reloads (debounced) whenever Docker emits an event whose
/// `Type` is in `types`. If the event stream fails or ends, falls back to polling every `pollInterval`
/// and re-attaches to the stream afterwards. Runs until the surrounding task is cancelled.
@MainActor
func runDockerRefreshLoop(
    docker: any DockerAPI,
    types: Set<String>,
    debounce: Duration = .milliseconds(300),
    pollInterval: Duration = .seconds(5),
    refresh: @escaping @MainActor () async -> Void
) async {
    await refresh()
    while !Task.isCancelled {
        var pending: Task<Void, Never>?
        do {
            for try await event in docker.events() where types.contains(event.type) {
                pending?.cancel()
                pending = Task { @MainActor in
                    try? await Task.sleep(for: debounce)
                    guard !Task.isCancelled else { return }
                    await refresh()
                }
            }
        } catch {
            // Stream failed; fall through to the polling fallback.
        }
        pending?.cancel()
        if Task.isCancelled { break }
        try? await Task.sleep(for: pollInterval)
        if Task.isCancelled { break }
        await refresh()
    }
}

extension View {
    /// Runs `refresh` now and on every Docker event of the given types (see `runDockerRefreshLoop`).
    func refreshOnDockerEvents(_ docker: any DockerAPI, types: Set<String>,
                               refresh: @escaping @MainActor () async -> Void) -> some View {
        task { await runDockerRefreshLoop(docker: docker, types: types, refresh: refresh) }
    }
}
