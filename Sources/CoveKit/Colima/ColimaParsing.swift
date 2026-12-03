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
}
