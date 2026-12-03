import SwiftUI
import CoveKit

extension Error {
    /// A short, human-friendly description. Docker's own message is kept but made readable.
    var friendlyMessage: String {
        guard let docker = self as? DockerError else { return localizedDescription }
        switch docker {
        case .http(let status, let message):
            let lower = message.lowercased()
            if lower.contains("in use") || lower.contains("being used") || lower.contains("active endpoints") || status == 409 {
                return "It is still in use by a container or network. Stop or remove whatever uses it, then try again.\n\nDocker said: \(message)"
            }
            return message.isEmpty ? "Docker returned status \(status)." : message
        default:
            return docker.localizedDescription
        }
    }
}

extension View {
    /// Presents an alert whenever `message` becomes non-nil, and clears it on dismiss.
    func errorAlert(_ title: String, message: Binding<String?>) -> some View {
        alert(title, isPresented: Binding(get: { message.wrappedValue != nil },
                                          set: { if !$0 { message.wrappedValue = nil } }),
              presenting: message.wrappedValue) { _ in
            Button("OK", role: .cancel) {}
        } message: { text in
            Text(text)
        }
    }
}
