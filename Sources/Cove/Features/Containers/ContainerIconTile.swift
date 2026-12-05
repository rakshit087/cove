import SwiftUI

/// Large rounded tile for a container, picked from its image name, with a status badge at the bottom-right.
/// Monochrome: a neutral tile with a white (primary) glyph; the badge is a `StatusDot`.
struct ContainerIconTile: View {
    let image: String
    let state: String
    var size: CGFloat = 32
    /// Bump to bounce the glyph (row clicked).
    var bounce = 0

    private struct Glyph { let symbol: String?; let mono: String; let color: Color }

    /// Known images; the first keyword found in the image reference wins.
    private static let known: [(keys: [String], glyph: Glyph)] = [
        (["postgres", "pg_meta"], Glyph(symbol: "cylinder.split.1x2.fill", mono: "Pg", color: Color(red: 0.2, green: 0.4, blue: 0.64))),
        (["mysql", "mariadb"], Glyph(symbol: "cylinder.split.1x2.fill", mono: "My", color: Color(red: 0.0, green: 0.46, blue: 0.62))),
        (["mongo"], Glyph(symbol: "leaf.fill", mono: "Mo", color: Color(red: 0.2, green: 0.6, blue: 0.3))),
        (["redis", "valkey"], Glyph(symbol: "square.stack.3d.up.fill", mono: "Re", color: Color(red: 0.8, green: 0.2, blue: 0.2))),
        (["nginx", "caddy", "traefik", "kong", "haproxy"], Glyph(symbol: "network", mono: "Nx", color: Color(red: 0.1, green: 0.6, blue: 0.35))),
        (["node", "bun", "deno"], Glyph(symbol: "hexagon.fill", mono: "N", color: Color(red: 0.35, green: 0.6, blue: 0.3))),
        (["python"], Glyph(symbol: nil, mono: "Py", color: Color(red: 0.25, green: 0.45, blue: 0.7))),
        (["golang", "/go:"], Glyph(symbol: nil, mono: "Go", color: Color(red: 0.0, green: 0.68, blue: 0.85))),
        (["supabase"], Glyph(symbol: "bolt.fill", mono: "Sb", color: Color(red: 0.2, green: 0.7, blue: 0.5))),
        (["rabbitmq", "kafka", "nats", "mailpit", "mailhog"], Glyph(symbol: "envelope.fill", mono: "Mq", color: Color(red: 0.9, green: 0.45, blue: 0.1))),
        (["elastic", "opensearch"], Glyph(symbol: "magnifyingglass", mono: "Es", color: Color(red: 0.0, green: 0.6, blue: 0.7))),
        (["busybox", "alpine", "ubuntu", "debian"], Glyph(symbol: "terminal.fill", mono: "$", color: Color(red: 0.4, green: 0.4, blue: 0.45))),
    ]

    private var glyph: Glyph {
        let n = image.lowercased()
        return Self.known.first { $0.keys.contains(where: n.contains) }?.glyph
            ?? Glyph(symbol: "shippingbox.fill", mono: "", color: Color(white: 0.5))
    }

    var body: some View {
        let g = glyph
        RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
            .fill(Brand.iconTile)
            .frame(width: size, height: size)
            .overlay {
                if let s = g.symbol {
                    Image(systemName: s).font(.system(size: size * 0.45, weight: .semibold)).foregroundStyle(Brand.icon)
                        .symbolEffect(.bounce, value: bounce)
                } else {
                    Text(g.mono).font(.system(size: size * 0.4, weight: .bold, design: .rounded)).foregroundStyle(Brand.icon)
                }
            }
            .opacity(state == "running" ? 1 : 0.7)
            .overlay(alignment: .bottomTrailing) {
                StatusDot(state: state, size: size * 0.3)
                    .background(Circle().fill(Color(nsColor: .windowBackgroundColor)).padding(-1.5))
                    .offset(x: 2, y: 2)
                    .accessibilityHidden(true)
            }
            .accessibilityLabel(state.capitalized)
    }
}
