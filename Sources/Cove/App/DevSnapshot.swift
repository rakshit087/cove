import AppKit

/// Dev aid: with COVE_SNAPSHOT=<folder>, writes a PNG of every visible window (sheets
/// included) a few seconds after launch, drawn by the app itself, so no screen-recording
/// permission is needed. COVE_SNAPSHOT_DELAY sets the wait in seconds (default 3).
@MainActor
enum DevSnapshot {
    static func scheduleIfRequested() {
        let env = ProcessInfo.processInfo.environment
        guard let dir = env["COVE_SNAPSHOT"], !dir.isEmpty else { return }
        let delay = env["COVE_SNAPSHOT_DELAY"].flatMap(Double.init) ?? 3
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(delay))
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            for (i, window) in NSApp.windows.enumerated() where window.isVisible {
                guard let view = window.contentView?.superview ?? window.contentView,
                      let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
                view.cacheDisplay(in: view.bounds, to: rep)
                let name = window.isSheet ? "sheet" : "window"
                try? rep.representation(using: .png, properties: [:])?
                    .write(to: URL(fileURLWithPath: "\(dir)/\(i)-\(name).png"))
            }
        }
    }
}
