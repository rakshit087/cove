import SwiftUI

struct AdvancedSettingsView: View {
    @Environment(AppModel.self) private var model

    private var colimaHomeEnv: String? {
        ProcessInfo.processInfo.environment["COLIMA_HOME"].flatMap { $0.isEmpty ? nil : $0 }
    }

    private var colimaDir: URL {
        if let env = colimaHomeEnv { return URL(fileURLWithPath: (env as NSString).expandingTildeInPath) }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".colima")
    }

    private var socketPath: String {
        (model.colima.dockerSocketPath(profile: model.selectedProfile) as NSString).abbreviatingWithTildeInPath
    }

    var body: some View {
        let binary = model.colima.binaryPath()
        Form {
            Section("Colima") {
                LabeledContent("Binary") {
                    Text(binary ?? "Not found")
                        .font(Brand.Typography.code)
                        .foregroundStyle(binary == nil ? .secondary : .primary)
                        .textSelection(.enabled)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                LabeledContent("COLIMA_HOME") {
                    Text(colimaHomeEnv ?? "Not set (using ~/.colima)")
                        .font(Brand.Typography.code)
                        .foregroundStyle(colimaHomeEnv == nil ? .secondary : .primary)
                        .textSelection(.enabled)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                // Moved from the old Profile tab: handy for DOCKER_HOST and other tools.
                LabeledContent("Docker socket") {
                    Text(socketPath)
                        .font(Brand.Typography.code)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help("Docker socket of the \(model.selectedProfileTitle) profile")
                }
            }
            Section {
                Button("Show Colima Folder in Finder") {
                    NSWorkspace.shared.open(colimaDir)
                }
                .disabled(!FileManager.default.fileExists(atPath: colimaDir.path))
                .help("Show Colima's data folder in Finder")
            }
        }
        .formStyle(.grouped)
    }
}

#Preview {
    AdvancedSettingsView().environment(AppModel.preview()).frame(width: 480, height: 280)
}
