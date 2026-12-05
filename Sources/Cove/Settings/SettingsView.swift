import SwiftUI

/// Standard Settings scene content: General, Profile, Advanced.
struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettingsView()
                .frame(width: 500, height: 210)
                .tabItem { Label("General", systemImage: "gearshape") }
            ProfileSettingsView()
                .frame(width: 500, height: 640)
                .tabItem { Label("Profile", systemImage: "cpu") }
            AdvancedSettingsView()
                .frame(width: 500, height: 220)
                .tabItem { Label("Advanced", systemImage: "wrench.and.screwdriver") }
        }
    }
}

#Preview {
    SettingsView().environment(AppModel.preview())
}
