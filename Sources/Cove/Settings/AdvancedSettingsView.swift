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

    var body: some View {
        let binary = model.colima.binaryPath()
        Form {
            Section("Colima") {
                LabeledContent("Binary") {
                    Text(binary ?? "Not found")
                        .font(.system(.body, design: .monospaced))
                        .foregroundStyle(binary == nil ? .secondary : .primary)
                        .textSelection(.enabled)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                LabeledContent("COLIMA_HOME") {
                    Text(colimaHomeEnv ?? "Not set (using ~/.colima)")
                        .font(.system(.body, design: .monospaced))
                        .foregroundStyle(colimaHomeEnv == nil ? .secondary : .primary)
                        .textSelection(.enabled)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            Section {
                Button("Open ~/.colima in Finder") {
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
