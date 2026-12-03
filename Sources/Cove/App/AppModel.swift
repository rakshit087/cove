import SwiftUI
import CoveKit

/// Sidebar destinations. Order here is sidebar order.
enum SidebarItem: String, CaseIterable, Identifiable, Hashable {
    case containers, images, volumes, networks
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var symbol: String {
        switch self {
        case .containers: "shippingbox"
        case .images: "square.stack.3d.up"
        case .volumes: "externaldrive"
        case .networks: "network"
        }
    }
}

/// App-wide state: Colima profiles, the selected profile, VM state, and the Docker client for it.
/// Owned by the app shell; feature screens read `docker` from here.
@MainActor
@Observable
final class AppModel {
    let colima: any ColimaControlling
    /// Builds a Docker client for a socket path. Swappable for previews/tests.
    let makeDocker: (String) -> any DockerAPI

    var profiles: [ColimaProfile] = []
    var selectedProfile: String = "default"
    var vmState: VMState = .unknown
    var selection: SidebarItem? = .containers
    /// nil when the selected profile's VM is not running.
    var docker: (any DockerAPI)?
    var lastError: String?

    init(colima: any ColimaControlling, makeDocker: @escaping (String) -> any DockerAPI) {
        self.colima = colima
        self.makeDocker = makeDocker
    }

    static func live() -> AppModel {
        if ProcessInfo.processInfo.environment["COVE_MOCK"] == "1" { return .preview() }
        return AppModel(colima: ColimaCLI(), makeDocker: { DockerClient(socketPath: $0) })
    }

    static func preview() -> AppModel {
        let mock = MockDocker()
        let m = AppModel(colima: MockColima(), makeDocker: { _ in mock })
        m.profiles = MockColima.sampleProfiles
        m.vmState = .running
        m.docker = mock
        return m
    }
}
