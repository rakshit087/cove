import Foundation
import CoveKit

enum ContainerSort: String, CaseIterable, Identifiable {
    case name = "Name", created = "Created", status = "Status"
    var id: String { rawValue }
}

struct ContainerGroup: Identifiable, Equatable {
    var project: String
    var containers: [ContainerSummary]
    var id: String { project }
    var runningCount: Int { containers.filter(\.isRunning).count }
}

struct ContainerLayout: Equatable {
    var groups: [ContainerGroup] = []
    var standalone: [ContainerSummary] = []
    var isEmpty: Bool { groups.isEmpty && standalone.isEmpty }
    var all: [ContainerSummary] { groups.flatMap(\.containers) + standalone }
}

/// Pure filter / sort / group logic for the containers list.
enum ContainerListLogic {
    static func isStopped(_ c: ContainerSummary) -> Bool {
        ["exited", "created", "dead"].contains(c.state)
    }

    static func matches(_ c: ContainerSummary, query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return true }
        let hay = [c.displayName, c.image, c.composeProject ?? "", c.composeService ?? ""]
        return hay.contains { $0.localizedCaseInsensitiveContains(q) }
    }

    private static func statusRank(_ c: ContainerSummary) -> Int {
        switch c.state {
        case "running": 0
        case "restarting", "paused": 1
        default: 2
        }
    }

    static func sorted(_ list: [ContainerSummary], by sort: ContainerSort) -> [ContainerSummary] {
        let byName: (ContainerSummary, ContainerSummary) -> Bool = {
            $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending
        }
        switch sort {
        case .name: return list.sorted(by: byName)
        case .created: return list.sorted { $0.created != $1.created ? $0.created > $1.created : byName($0, $1) }
        case .status: return list.sorted { statusRank($0) != statusRank($1) ? statusRank($0) < statusRank($1) : byName($0, $1) }
        }
    }

    static func layout(_ containers: [ContainerSummary], query: String, showStopped: Bool, sort: ContainerSort) -> ContainerLayout {
        let visible = containers.filter { (showStopped || !isStopped($0)) && matches($0, query: query) }
        var byProject: [String: [ContainerSummary]] = [:]
        var standalone: [ContainerSummary] = []
        for c in visible {
            if let p = c.composeProject, !p.isEmpty { byProject[p, default: []].append(c) } else { standalone.append(c) }
        }
        let groups = byProject.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .map { ContainerGroup(project: $0, containers: sorted(byProject[$0]!, by: sort)) }
        return ContainerLayout(groups: groups, standalone: sorted(standalone, by: sort))
    }

    /// Distinct published ports (Docker reports IPv4 and IPv6 bindings separately).
    static func publishedPorts(_ c: ContainerSummary) -> [PortBinding] {
        var seen = Set<String>()
        return c.ports.filter { $0.publicPort != nil }
            .sorted { ($0.publicPort ?? 0) < ($1.publicPort ?? 0) }
            .filter { seen.insert("\($0.publicPort!)/\($0.privatePort)/\($0.type)").inserted }
    }
}
