import SwiftUI
import CoveKit

/// Bottom of the sidebar: the selected profile's llama and name, and its CPU / memory / disk allocation.
struct SidebarFooter: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                ProfileAvatar(name: model.selectedProfile, status: model.avatarStatus(for: model.selectedProfile))
                    .accessibilityHidden(true)
                Text(model.selectedProfileTitle)
                    .font(.callout.weight(.medium))
                    .lineLimit(1)
            }
            if let resources {
                Text(resources)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            ProfileDots().padding(.top, 2)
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

/// Sidebar destination row. The selected row gets a soft lime fill with lime icon and text
/// (dimmed while the window is inactive); other rows are plain white (primary) with a faint
/// hover highlight. Icons sit in a fixed box so every label starts at the same x.
struct SidebarRow: View {
    let title: String
    let systemImage: String
    let isSelected: Bool
    let action: () -> Void
    @Environment(\.appearsActive) private var appearsActive
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    init(item: SidebarItem, isSelected: Bool, action: @escaping () -> Void) {
        self.title = item.title; self.systemImage = item.symbol
        self.isSelected = isSelected; self.action = action
    }

    var body: some View {
        let ink: AnyShapeStyle = isSelected ? AnyShapeStyle(Brand.selectionText.opacity(appearsActive ? 1 : 0.7))
                                            : AnyShapeStyle(.primary)
        Button {
            action()
        } label: {
            HStack(spacing: Brand.Metrics.sidebarIconGap) {
                Image(systemName: systemImage)
                    .font(.system(size: Brand.Metrics.sidebarIconSize, weight: .medium))
                    .frame(width: Brand.Metrics.sidebarIconBox)
                Text(title)
                    .fontWeight(isSelected ? .semibold : .regular)
                Spacer(minLength: 0)
            }
            .foregroundStyle(ink)
            .padding(.horizontal, Brand.Metrics.sidebarRowPaddingH)
            .frame(height: Brand.Metrics.sidebarRowHeight)
            .background { SelectionFill(isSelected: isSelected, isHovering: hovering) }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressDimButtonStyle())
        // Rows run edge to edge of the list's own inset, like the native selection.
        .listRowInsets(EdgeInsets())
        .onHover { hovering = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .animation(reduceMotion ? nil : .smooth(duration: 0.2), value: isSelected)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hovering)
    }

}
