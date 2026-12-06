import SwiftUI

/// Standard Settings scene content: General and Advanced. A profile's settings live in its
/// own editor (Edit Profile…).
struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettingsView()
                .frame(width: 500, height: 210)
                .tabItem { Label("General", systemImage: "gearshape") }
            AdvancedSettingsView()
                .frame(width: 500, height: 270)
                .tabItem { Label("Advanced", systemImage: "wrench.and.screwdriver") }
        }
    }
}

#Preview {
    SettingsView().environment(AppModel.preview())
}
