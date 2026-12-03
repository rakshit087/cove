import SwiftUI
import CoveKit

struct ContainerContextMenu: View {
    let container: ContainerSummary
    let store: ContainersStore

    var body: some View {
        Button(container.isRunning ? "Stop" : "Start",
               systemImage: container.isRunning ? "stop.fill" : "play.fill") { store.toggle(container) }
        Button("Restart", systemImage: "arrow.clockwise") { store.run(.restart, [container.id]) }
        Button("Delete…", systemImage: "trash", role: .destructive) { store.confirmDelete([container]) }
        Divider()
        Button("Open in Browser", systemImage: "safari") {
            if let port = container.firstPublishedPort { Browser.open(port: port) }
        }
        .disabled(container.firstPublishedPort == nil)
        Divider()
        Button("Copy ID") { Clipboard.copy(container.id) }
        Button("Copy Name") { Clipboard.copy(container.displayName) }
        Button("Copy Image") { Clipboard.copy(container.image) }
    }
}
