import SwiftUI
import CoveKit

@main
struct CoveApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel.live()
    @AppStorage("showMenuBarIcon") private var showMenuBarIcon = true
    @State private var menuContainers = MenuBarContainers()

    var body: some Scene {
        WindowGroup("Cove", id: "main") {
            ContentView()
                .environment(model)
                .tint(Brand.accent)
                .frame(minWidth: 960, minHeight: 540)
        }
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(after: .appInfo) {
                CheckForUpdatesButton()
            }
            // Cmd-1 ... Cmd-4 switch sidebar items.
            CommandGroup(after: .sidebar) {
                Divider()
                ForEach(Array(SidebarItem.allCases.enumerated()), id: \.element) { index, item in
                    Button(item.title) { model.selection = item }
                        .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
                }
            }
            // Ctrl-1 ... Ctrl-9 jump to a profile; Cmd-Opt-Left / Right move to the previous / next one.
            CommandMenu("Profile") {
                Button("Previous Profile") { model.selectAdjacentProfile(-1) }
                    .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
                Button("Next Profile") { model.selectAdjacentProfile(1) }
                    .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
                Divider()
                ForEach(Array(model.profileNames.prefix(9).enumerated()), id: \.element) { index, name in
                    Button(name) { model.selectProfile(at: index) }
                        .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .control)
                }
            }
            CommandGroup(replacing: .help) {
                Button("Welcome to Cove…") { model.showOnboarding = true }
            }
            CommandMenu("VM") {
                Button("New Profile…") { model.showNewProfile = true }
                    .keyboardShortcut("n", modifiers: [.command, .shift])
                    .disabled(model.vmState.isBusy || model.vmState == .notInstalled)
                Button("Edit Profile…") { model.showEditProfile = true }
                    .keyboardShortcut(",", modifiers: [.command, .option])
                    .disabled(!model.canEditProfile)
                Button("Delete Profile…") { model.requestDelete() }
                    .disabled(!model.canDeleteProfile)
                Divider()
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

        // A native menu, in system colours (no lime).
        MenuBarExtra(isInserted: $showMenuBarIcon) {
            MenuBarMenu(store: menuContainers)
                .environment(model)
        } label: {
            MenuBarLabel(state: model.vmState)
                .task { menuContainers.start(model) }
        }
        .menuBarExtraStyle(.menu)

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
        // One window; no "Show Tab Bar" / "Show All Tabs" in the View menu.
        NSWindow.allowsAutomaticWindowTabbing = false
        // Dev aid: COVE_APPEARANCE=light|dark forces the app's appearance (for screenshots).
        switch ProcessInfo.processInfo.environment["COVE_APPEARANCE"] {
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        default: break
        }
        // A bundled app gets its icon from Assets.car (or Cove.icns); unbundled, draw it.
        if Bundle.main.bundleURL.pathExtension != "app" {
            NSApp.applicationIconImage = AppIconArt.image(size: 512)
        }
        // Starts Sparkle's scheduled checks (no-op outside a bundled release build).
        _ = Updater.shared
        NSApp.activate(ignoringOtherApps: true)
    }
}
