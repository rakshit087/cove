import Foundation

/// What a `colima start` is doing, read from its log, for the Starting screen.
public struct StartProgress: Equatable, Sendable {
    /// The VM image is (or will be) downloaded: only on a profile's first start.
    public var downloading: Bool
    /// The current step in plain words ("Starting the VM…"), when the log says.
    public var phase: String?

    /// `firstStart`: the profile was not in `colima list` when the start began, so Colima
    /// creates it and downloads an image. The log then corrects either way: Lima's "Using the
    /// existing instance" means no download; a "download" line means one is running.
    public static func read(_ lines: [String], firstStart: Bool) -> StartProgress {
        var downloading = firstStart
        var phase: String?
        for line in lines {
            let l = line.lowercased()
            if l.contains("using the existing instance") { downloading = false }
            if l.contains("download") && !l.contains("downloaded") { downloading = true }
            if let p = Self.phase(of: l) { phase = p }
        }
        return StartProgress(downloading: downloading, phase: phase)
    }

    /// Colima tags each step with `context=vm|docker|containerd|kubernetes`.
    static func phase(of l: String) -> String? {
        if l.contains("download") && !l.contains("downloaded") { return "Downloading the VM image…" }
        if l.contains("context=vm") {
            if l.contains("creating") { return "Creating the VM…" }
            if l.contains("starting") { return "Starting the VM…" }
        }
        if l.contains("context=docker") || l.contains("context=containerd") {
            if l.contains("provisioning") { return "Setting up the container runtime…" }
            if l.contains("starting") { return "Starting the container runtime…" }
        }
        if l.contains("context=kubernetes") { return "Setting up Kubernetes…" }
        if l.contains("level=info msg=done") || l.hasSuffix(" done") { return "Finishing…" }
        return nil
    }
}
