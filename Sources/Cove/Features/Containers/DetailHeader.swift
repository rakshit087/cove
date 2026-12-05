import SwiftUI

/// Top bar of a detail pane (a container, a group, or a Kubernetes object): a leading icon in a fixed box, the name
/// over a status line, then the pane's icon buttons as glass capsules. One component so both
/// panes have the same height, padding and type.
struct DetailHeader<Leading: View, Actions: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder let leading: Leading
    @ViewBuilder let actions: Actions

    /// Box the leading icon or tile is centred in.
    static var iconBox: CGFloat { 32 }

    var body: some View {
        HStack(spacing: 10) {
            leading
                .frame(width: Self.iconBox, height: Self.iconBox)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.headline).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            HStack(spacing: 2) { actions }
                .modifier(PanelControlStyle(size: .regular))
        }
        .padding(.horizontal, Brand.Metrics.detailPaddingH)
        .padding(.vertical, Brand.Metrics.detailPaddingV)
    }
}
