import SwiftUI

/// Standard Settings scene content: General, Profile, Advanced.
struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettingsView()
                .tabItem { Label("General", systemImage: "gearshape") }
            ProfileSettingsView()
                .tabItem { Label("Profile", systemImage: "cpu") }
            AdvancedSettingsView()
                .tabItem { Label("Advanced", systemImage: "wrench.and.screwdriver") }
        }
        .frame(width: 500, height: 380)
    }
}

#Preview {
    SettingsView().environment(AppModel.preview())
}
