import Foundation

/// Socket path for integration tests. Tests are skipped when unset.
enum IntegrationEnv {
    static var dockerSocket: String? {
        let v = ProcessInfo.processInfo.environment["COVE_DOCKER_SOCKET"]
        return (v?.isEmpty == false) ? v : nil
    }
}
