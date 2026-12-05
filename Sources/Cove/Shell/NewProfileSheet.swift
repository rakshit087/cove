import SwiftUI
import CoveKit

/// Asks for a name for a new Colima profile and selects it. Nothing starts here: Colima
/// creates the profile and its VM when the user presses Start.
struct NewProfileSheet: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        CreateNameSheet(
            title: "New Profile", fieldLabel: "Name", placeholder: "dev",
            subtitle: "A profile is a separate Colima VM with its own containers, images and volumes.",
            systemImage: "plus.circle",
            footnote: "The VM is created when you start it. Use letters, numbers, “-” or “_”.",
            validate: { name in
                if model.profiles.contains(where: { $0.name == name }) { return "A profile named “\(ColimaProfile.displayName(for: name))” already exists." }
                return AppModel.isValidProfileName(name)
                    ? nil : "Use letters, numbers, “-” or “_”, starting with a letter or number."
            },
            create: { name in model.prepareNewProfile(name) })
    }
}
