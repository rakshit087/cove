import SwiftUI
import CoveKit

/// Bottom of the sidebar: selected profile, status dot, and its CPU / memory / disk allocation.
struct SidebarFooter: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                ColorDot(color: model.vmState.tint)
                Text(model.selectedProfile)
                    .font(.callout.weight(.medium))
                    .lineLimit(1)
                Spacer(minLength: 0)
                Text(model.vmState.label)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let resources {
                Text(resources)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
        .help("Selected Colima profile and its allocated resources")
        .accessibilityElement(children: .combine)
    }

    private var resources: String? {
        guard let p = model.currentProfile else { return nil }
        var parts: [String] = []
        if let cpus = p.cpus { parts.append("\(cpus) CPU") }
        if let mem = p.memory { parts.append(Fmt.vmSize(mem)) }
        if let disk = p.disk { parts.append(Fmt.vmSize(disk) + " disk") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

#Preview {
    SidebarFooter()
        .environment(AppModel.preview())
        .frame(width: 220)
}
