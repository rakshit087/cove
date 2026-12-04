import SwiftUI
import CoveKit

@main
struct CoveApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel.live()
    @AppStorage("showMenuBarIcon") private var showMenuBarIcon = true

    var body: some Scene {
        WindowGroup("Cove", id: "main") {
            ContentView()
                .environment(model)
                .tint(Brand.accent)
                .frame(minWidth: 960, minHeight: 540)
        }
        .windowToolbarStyle(.unified)
        .commands {
            // Cmd-1 ... Cmd-4 switch sidebar items.
            CommandGroup(after: .sidebar) {
                Divider()
                ForEach(Array(SidebarItem.allCases.enumerated()), id: \.element) { index, item in
                    Button(item.title) { model.selection = item }
                        .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
                }
            }
            CommandMenu("VM") {
                Button("Start") { model.start() }
                    .keyboardShortcut("s", modifiers: [.command, .option])
                    .disabled(!(model.vmState == .stopped || model.vmState == .unknown))
                Button("Stop") { model.stop() }
                    .keyboardShortcut(".", modifiers: [.command, .option])
                    .disabled(model.vmState != .running && model.vmState != .stuck)
                Button("Restart") { model.restart() }
                    .keyboardShortcut("r", modifiers: [.command, .option])
                    .disabled(model.vmState != .running)
                Divider()
                Button("Force Stop") { model.stop(force: true) }
                    .disabled(model.vmState == .stopped || model.vmState == .notInstalled)
            }
        }

        MenuBarExtra(isInserted: $showMenuBarIcon) {
            MenuBarView()
                .environment(model)
                .tint(Brand.accent)
        } label: {
            MenuBarLabel(state: model.vmState)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .environment(model)
                .tint(Brand.accent)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Running from `swift run` has no bundle; make sure we still get a Dock icon and focus.
        NSApp.setActivationPolicy(.regular)
        // A bundled app gets its icon from AppIcon.icns; unbundled, draw it.
        if Bundle.main.bundleURL.pathExtension != "app" {
            NSApp.applicationIconImage = AppIconArt.image(size: 512)
        }
        NSApp.activate(ignoringOtherApps: true)
    }
}
