import SwiftUI
import CoveKit

/// The settings form shared by New Profile and Edit Profile.
///
/// With `original` set (editing), the settings Colima fixes at creation (runtime, architecture,
/// VM type, mount type) are shown read-only, the disk cannot go below its current size, and a
/// reachable IP address cannot be turned off once on.
struct ProfileForm: View {
    @Binding var draft: ProfileDraft
    var original: ProfileDraft?
    var disabled = false

    private let hostCPUs = ProcessInfo.processInfo.activeProcessorCount
    private let hostMemoryGiB = max(Int(ProcessInfo.processInfo.physicalMemory >> 30), 2)
    private var isEditing: Bool { original != nil }
    private var minDisk: Int { original?.diskGiB ?? 10 }

    var body: some View {
        Form {
            Section {
                stepperRow("CPUs", value: $draft.cpus, range: 1...max(hostCPUs, draft.cpus),
                           text: "\(draft.cpus)", changed: original.map { $0.cpus != draft.cpus })
                stepperRow("Memory", value: $draft.memoryGiB, range: 1...max(hostMemoryGiB, draft.memoryGiB),
                           text: size(draft.memoryGiB), changed: original.map { $0.memoryGiB != draft.memoryGiB })
                stepperRow("Disk", value: $draft.diskGiB, range: minDisk...max(ProfileDraft.maxDiskGiB, draft.diskGiB),
                           step: ProfileDraft.diskStep, text: size(draft.diskGiB),
                           changed: original.map { $0.diskGiB != draft.diskGiB })
            } header: {
                Text("Resources")
            } footer: {
                note(isEditing
                     ? "Disk can only grow. New sizes take effect when the VM starts."
                     : "This Mac has \(hostCPUs) CPUs and \(size(hostMemoryGiB)) of memory. The disk grows as it fills, up to this size.")
            }

            Section {
                if isEditing {
                    lockedRow("Runtime", runtimeName(draft.runtime))
                    lockedRow("Architecture", archName(draft.arch))
                    lockedRow("Virtual machine", vmTypeName(draft.vmType))
                    lockedRow("File sharing", draft.mountType)
                } else {
                    Picker("Runtime", selection: $draft.runtime) {
                        ForEach(ProfileDraft.runtimes, id: \.self) { Text(runtimeName($0)).tag($0) }
                    }
                    Picker("Architecture", selection: $draft.arch) {
                        ForEach(ProfileDraft.arches, id: \.self) { Text(archName($0)).tag($0) }
                    }
                    Picker("Virtual machine", selection: $draft.vmType) {
                        ForEach(ProfileDraft.vmTypes, id: \.self) { Text(vmTypeName($0)).tag($0) }
                    }
                    .disabled(draft.arch != ProfileDraft.hostArch)
                    Picker("File sharing", selection: $draft.mountType) {
                        ForEach(ProfileDraft.mountTypes(for: draft.vmType), id: \.self) { Text($0).tag($0) }
                    }
                }
            } header: {
                Text("Machine")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    if isEditing {
                        note("These are fixed when a profile is created. To change them, delete the profile and create it again.")
                    } else if draft.arch != ProfileDraft.hostArch {
                        note("\(archName(draft.arch)) runs under emulation with QEMU, which is much slower.")
                    }
                    if draft.runtime == "containerd" {
                        warning("Cove's Containers, Images, Volumes and Networks screens need the Docker runtime. With containerd, use nerdctl in a terminal.")
                    }
                }
            }

            Section("Features") {
                toggleRow("Kubernetes", "Runs a k3s cluster in the VM.", isOn: $draft.kubernetes,
                          changed: original.map { $0.kubernetes != draft.kubernetes })
                if draft.rosettaAvailable() {
                    toggleRow("Rosetta", "Runs Intel (amd64) images faster on Apple silicon.", isOn: $draft.rosetta,
                              changed: original.map { $0.rosetta != draft.rosetta })
                }
                toggleRow("Reachable IP address",
                          original?.networkAddress == true
                              ? "The VM has its own address on this Mac. Colima cannot turn this off."
                              : "Gives the VM its own address on this Mac. Cannot be turned off later.",
                          isOn: $draft.networkAddress,
                          changed: original.map { $0.networkAddress != draft.networkAddress })
                    .disabled(original?.networkAddress == true)
            }
        }
        .formStyle(.grouped)
        .disabled(disabled)
        .onChange(of: draft.arch) { _, _ in draft.normalize() }
        .onChange(of: draft.vmType) { _, _ in draft.normalize() }
    }

    // MARK: Rows

    private func stepperRow(_ title: String, value: Binding<Int>, range: ClosedRange<Int>, step: Int = 1,
                            text: String, changed: Bool?) -> some View {
        LabeledContent {
            HStack(spacing: 8) {
                Text(text).monospacedDigit().foregroundStyle(changed == true ? Brand.selectionText : .primary)
                Stepper(title, value: value, in: range, step: step).labelsHidden()
            }
        } label: {
            changedLabel(title, changed: changed == true)
        }
    }

    private func toggleRow(_ title: String, _ detail: String, isOn: Binding<Bool>, changed: Bool?) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 2) {
                changedLabel(title, changed: changed == true)
                Text(detail).font(Brand.Typography.fieldNote).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .toggleStyle(.switch)
    }

    private func lockedRow(_ title: String, _ value: String) -> some View {
        LabeledContent(title) {
            Label(value, systemImage: "lock.fill")
                .labelStyle(TrailingIconLabel())
                .foregroundStyle(.secondary)
        }
    }

    /// Title with a lime dot when the value differs from the profile's current one.
    private func changedLabel(_ title: String, changed: Bool) -> some View {
        HStack(spacing: 6) {
            Text(title)
            if changed {
                Circle().fill(Brand.running).frame(width: 6, height: 6)
                    .accessibilityLabel("changed")
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(Brand.Typography.fieldNote).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func warning(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.triangle.fill")
            .font(Brand.Typography.fieldNote)
            .foregroundStyle(Brand.statusWarning)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Names

    private func size(_ gib: Int) -> String { Fmt.vmSize(Int64(gib) << 30) }
    private func runtimeName(_ r: String) -> String { r == "docker" ? "Docker" : r }
    private func archName(_ a: String) -> String {
        a == "aarch64" ? "ARM64 (aarch64)" : a == "x86_64" ? "Intel (x86_64)" : a
    }
    private func vmTypeName(_ v: String) -> String {
        v == "vz" ? "Apple Virtualization" : v == "qemu" ? "QEMU" : v
    }
}

/// Title then icon, for the lock on fixed settings.
private struct TrailingIconLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.title
            configuration.icon.imageScale(.small)
        }
    }
}
