import SwiftUI
import ServiceManagement

struct GeneralSettingsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("showMenuBarIcon") private var showMenuBarIcon = true
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    @ObservedObject private var updater = Updater.shared

    var body: some View {
        Form {
            Section {
                Toggle("Launch Cove at login", isOn: launchBinding)
                    .help("Open Cove automatically when you log in")
                if let loginError {
                    Text(loginError)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Toggle("Show menu bar icon", isOn: $showMenuBarIcon)
                    .help("Show the Cove status icon in the menu bar")
            }
            if updater.isAvailable {
                Section {
                    Toggle("Automatically check for updates", isOn: $updater.automaticallyChecksForUpdates)
                        .help("Check for a new version of Cove once a day")
                    LabeledContent("Version") {
                        HStack {
                            Text(AppVersion.display).foregroundStyle(.secondary)
                            Button("Check Now") { updater.checkForUpdates() }
                                .disabled(!updater.canCheckForUpdates)
                        }
                    }
                }
            }
            Section {
                LabeledContent("Welcome cards") {
                    Button("Show Again") { model.showOnboarding = true }
                }
                .help("Open the welcome cards and Default profile setup in the main window")
            }
        }
        .formStyle(.grouped)
        .onAppear { launchAtLogin = SMAppService.mainApp.status == .enabled }
    }

    private var launchBinding: Binding<Bool> {
        Binding(get: { launchAtLogin }, set: { setLaunchAtLogin($0) })
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            // Fails when the app is not a signed, installed bundle (for example `swift run`).
            loginError = "Could not change the login item: \(error.localizedDescription)"
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}

#Preview {
    GeneralSettingsView().environment(AppModel.preview()).frame(width: 480, height: 200)
}
