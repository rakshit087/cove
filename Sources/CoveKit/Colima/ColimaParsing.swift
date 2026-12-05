import Foundation

/// Pure parsing of colima command output.
public enum ColimaParsing {
    /// `colima list --json` prints NDJSON (one object per line). Tolerates blank lines and
    /// trailing whitespace; empty output means no profiles.
    public static func parseProfiles(_ data: Data) throws -> [ColimaProfile] {
        let text = String(decoding: data, as: UTF8.self)
        let decoder = JSONDecoder()
        var profiles: [ColimaProfile] = []
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            do {
                profiles.append(try decoder.decode(ColimaProfile.self, from: Data(line.utf8)))
            } catch {
                throw ColimaError.decoding("colima list: \(error.localizedDescription)")
            }
        }
        return profiles
    }

    /// `colima status <profile> --json` prints a single object.
    public static func parseStatus(_ data: Data) throws -> ColimaStatus {
        do {
            return try JSONDecoder().decode(ColimaStatus.self, from: data)
        } catch {
            throw ColimaError.decoding("colima status: \(error.localizedDescription)")
        }
    }

    /// Reads the settings Cove shows from a profile's `colima.yaml`. Not a general YAML parser:
    /// it reads top-level `key: value` lines and one level of nesting (`kubernetes.enabled`,
    /// `network.address`), skipping comments, lists and anything else.
    public static func parseConfig(_ yaml: String) -> ColimaConfig {
        var values: [String: String] = [:]
        var parent: String?
        for raw in yaml.split(whereSeparator: \.isNewline) {
            let line = String(raw)
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") || trimmed.hasPrefix("-") { continue }
            guard let colon = trimmed.firstIndex(of: ":") else { continue }
            let key = String(trimmed[..<colon])
            var value = trimmed[trimmed.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if let hash = value.range(of: " #") { value = String(value[..<hash.lowerBound]).trimmingCharacters(in: .whitespaces) }
            if value.count >= 2, let f = value.first, f == "\"" || f == "'", value.last == f { value = String(value.dropFirst().dropLast()) }
            let indented = line.first == " " || line.first == "\t"
            if !indented {
                parent = value.isEmpty ? key : nil
                if !value.isEmpty { values[key] = value }
            } else if let parent, !value.isEmpty {
                values[parent + "." + key] = value
            }
        }
        func bool(_ k: String) -> Bool? { values[k].flatMap { ["true": true, "false": false][$0.lowercased()] } }
        func text(_ k: String) -> String? { values[k].flatMap { $0.isEmpty || $0 == "null" ? nil : $0 } }
        return ColimaConfig(cpus: values["cpu"].flatMap { Int($0) },
                            memoryGiB: values["memory"].flatMap { Double($0) },
                            diskGiB: values["disk"].flatMap { Int($0) },
                            arch: text("arch"), runtime: text("runtime"), vmType: text("vmType"),
                            mountType: text("mountType"), kubernetes: bool("kubernetes.enabled"),
                            rosetta: bool("rosetta"), networkAddress: bool("network.address"))
    }
}
