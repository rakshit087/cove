import Foundation

/// Small shared formatters used by the UI.
public enum Fmt {
    public static func bytes(_ n: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: n, countStyle: .file)
    }

    /// 1024-based, matching how Colima sizes VMs ("2 GB" for 2 GiB of memory).
    public static func vmSize(_ n: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: n, countStyle: .memory)
    }

    public static func relative(unixSeconds: Int64, now: Date = .now) -> String {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .abbreviated
        return f.localizedString(for: Date(timeIntervalSince1970: TimeInterval(unixSeconds)), relativeTo: now)
    }

    /// "0.0.0.0:8080→80/tcp"
    public static func port(_ p: PortBinding) -> String {
        if let pub = p.publicPort { return "\(pub)→\(p.privatePort)/\(p.type)" }
        return "\(p.privatePort)/\(p.type)"
    }
}
