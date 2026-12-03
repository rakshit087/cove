import SwiftUI
import CoveKit

/// Placeholder until the live logs tab lands.
struct ContainerLogsTab: View {
    let containerID: String
    let docker: any DockerAPI

    var body: some View {
        ContentUnavailableView("Logs", systemImage: "text.alignleft")
    }
}
