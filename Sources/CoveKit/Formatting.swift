import Foundation

/// Small shared formatters used by the UI.
public enum Fmt {
    /// "3 images", "1 image", "No images"; with `total` above `shown`, "2 of 4 images" (a filter is on).
    public static func count(_ shown: Int, of total: Int? = nil, _ noun: String) -> String {
        let total = total ?? shown
        let plural = total == 1 ? noun : noun + "s"
        if total == 0 { return "No \(noun)s" }
        if shown < total { return "\(shown) of \(total) \(plural)" }
        return "\(total) \(plural)"
    }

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
