import SwiftUI
import CoveKit

/// Detail content shown while no Docker connection is available, specific to the VM state.
struct VMUnavailableView: View {
    @Environment(AppModel.self) private var model

    static let installCommand = "brew install colima docker"
    @State private var copiedInstall = false

    var body: some View {
        switch model.vmState {
        case .starting:
            StartingView()
        case .stopping:
            ContentUnavailableView {
                Label("Stopping Colima", systemImage: "power")
            } description: {
                ProgressView().controlSize(.small)
            }
        case .notInstalled:
            ContentUnavailableView {
                Label("Colima Not Installed", systemImage: "exclamationmark.triangle")
            } description: {
                Text("Cove needs Colima and the Docker command line tools. Install them with Homebrew:")
            } actions: {
                VStack(spacing: 10) {
                    Text(Self.installCommand)
                        .font(Brand.Typography.code)
                        .textSelection(.enabled)
                        .padding(.horizontal, Brand.Metrics.fieldPaddingH)
                        .padding(.vertical, Brand.Metrics.fieldPaddingV)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: Brand.Metrics.cornerRadius))
                    HStack {
                        Button {
                            Clipboard.copy(Self.installCommand)
                            flashCopied($copiedInstall)
                        } label: {
                            // Same title either way so the button does not change width.
                            Label("Copy Command", systemImage: copiedInstall ? "checkmark" : "doc.on.doc")
                        }
                        Button { Task { await model.refresh() } } label: {
                            Label("Check Again", systemImage: "arrow.clockwise")
                        }
                    }
                    // Size to the labels, not to the command box above.
                    .fixedSize()
                }
            }
        case .stuck:
            ContentUnavailableView {
                Label("Colima Not Responding", systemImage: "exclamationmark.octagon")
            } description: {
                Text("The VM for \u{201C}\(model.selectedProfileTitle)\u{201D} reports it is running, but Docker has not answered for more than \(Int(AppModel.stuckThreshold)) seconds. Force stopping ends the VM process so you can start it again.")
            } actions: {
                Button("Force Stop", role: .destructive) { model.stop(force: true) }
                    .buttonStyle(.borderedProminent)
            }
        case .unknown:
            ContentUnavailableView {
                ProgressView()
            } description: {
                Text("Checking Colima…")
            }
        case .stopped, .running:
            // `.running` with no client is the instant before the first poll connects.
            ContentUnavailableView {
                Label("Colima Not Running", systemImage: "power")
            } description: {
                Text("Start the \u{201C}\(model.selectedProfileTitle)\u{201D} VM to see containers, images, volumes and networks.")
            } actions: {
                Button("Start Colima") { model.start() }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.vmState == .running)
            }
        }
    }
}

/// Progress plus live-scrolling monospaced `colima start` output.
private struct StartingView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 12) {
            ProgressView().controlSize(.large)
            Text("Starting \u{201C}\(model.selectedProfileTitle)\u{201D}…")
                .font(.title2.weight(.semibold))
            // Only a first start downloads an image; later starts reuse the VM.
            let progress = model.startProgress
            Text(progress.downloading
                 ? "Downloading the VM image. The first start can take a few minutes."
                 : progress.phase ?? "Booting the VM…")
                .font(.callout)
                .foregroundStyle(.secondary)
                .contentTransition(.opacity)
                .animation(.easeInOut(duration: 0.2), value: progress)
            // No empty box before `colima start` prints its first line.
            if !model.startLog.isEmpty { logView }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var logView: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(model.startLog.enumerated()), id: \.offset) { index, line in
                        Text(line)
                            .font(Brand.Typography.codeSmall)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id(index)
                    }
                }
                .padding(Brand.Metrics.fieldPaddingH)
            }
            .onChange(of: model.startLog.count) { _, count in
                guard count > 0 else { return }
                withAnimation { proxy.scrollTo(count - 1, anchor: .bottom) }
            }
        }
        .frame(maxWidth: 560, maxHeight: 260)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: Brand.Metrics.cornerRadius))
        .overlay(RoundedRectangle(cornerRadius: Brand.Metrics.cornerRadius).strokeBorder(.separator))
    }
}

#Preview("Stopped") {
    let m = AppModel.preview()
    m.vmState = .stopped; m.docker = nil
    return VMUnavailableView().environment(m).frame(width: 600, height: 420)
}

#Preview("Starting") {
    let m = AppModel.preview()
    m.vmState = .starting; m.docker = nil
    m.startLog = ["INFO[0000] starting colima", "INFO[0001] creating and starting ...", "INFO[0004] provisioning ..."]
    return VMUnavailableView().environment(m).frame(width: 600, height: 420)
}

#Preview("Not installed") {
    let m = AppModel.preview()
    m.vmState = .notInstalled; m.docker = nil
    return VMUnavailableView().environment(m).frame(width: 600, height: 420)
}

#Preview("Stuck") {
    let m = AppModel.preview()
    m.vmState = .stuck; m.docker = nil
    return VMUnavailableView().environment(m).frame(width: 600, height: 420)
}
