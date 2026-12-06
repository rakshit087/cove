import SwiftUI
import CoveKit

/// Welcome cards: what Cove is, the four screens, shortcuts and gestures, then setting up the
/// Default profile. Shown on first launch and from Help › Welcome to Cove….
/// Back / Next, the page dots, the arrow keys and a horizontal drag all change cards.
struct OnboardingView: View {
    let onFinish: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var page = 0
    /// +1 when moving forward, -1 back: cards slide in from that side.
    @State private var direction = 1

    private static let pageCount = 4

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                card(page)
                    .id(page)
                    .transition(transition)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 30).onEnded { g in
                if g.translation.width < -60 { go(1) } else if g.translation.width > 60 { go(-1) }
            })

            Divider()
            footer
                .padding(.horizontal, Brand.Metrics.sheetPadding)
                .padding(.vertical, 14)
        }
        .frame(width: Brand.Metrics.onboardingSize.width, height: Brand.Metrics.onboardingSize.height)
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(.rightArrow) { go(1); return .handled }
        .onKeyPress(.leftArrow) { go(-1); return .handled }
    }

    private var transition: AnyTransition {
        if reduceMotion { return .opacity }
        return .asymmetric(insertion: .move(edge: direction > 0 ? .trailing : .leading).combined(with: .opacity),
                           removal: .move(edge: direction > 0 ? .leading : .trailing).combined(with: .opacity))
    }

    private func go(_ step: Int) {
        let next = page + step
        guard (0..<Self.pageCount).contains(next) else { return }
        direction = step
        withAnimation(reduceMotion ? .easeInOut(duration: 0.15) : .spring(response: 0.4, dampingFraction: 0.86)) {
            page = next
        }
    }

    private var footer: some View {
        HStack {
            Button("Skip", action: onFinish)
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .opacity(page == Self.pageCount - 1 ? 0 : 1)
                .disabled(page == Self.pageCount - 1)
            Spacer()
            PageDots(count: Self.pageCount, current: page) { i in go(i - page) }
            Spacer()
            HStack(spacing: 8) {
                if page > 0 {
                    Button("Back") { go(-1) }.modifier(SecondarySheetButton())
                }
                if page < Self.pageCount - 1 {
                    Button("Next") { go(1) }.keyboardShortcut(.defaultAction)
                } else {
                    Button("Done", action: onFinish).keyboardShortcut(.defaultAction)
                }
            }
            .controlSize(.large)
        }
    }

    @ViewBuilder
    private func card(_ page: Int) -> some View {
        switch page {
        case 0:
            OnboardingCard(symbol: nil, title: "Welcome to Cove",
                           text: "A home for Colima on your Mac. Start and stop the VM, and look after your containers, images, volumes and networks in one place.") {
                EmptyView()
            }
        case 1:
            OnboardingCard(symbol: "square.grid.2x2", title: "Everything at a glance",
                           text: "The sidebar has a screen for each part of Docker.") {
                VStack(alignment: .leading, spacing: 10) {
                    FeatureLine(symbol: SidebarItem.containers.symbol, title: "Containers", text: "Start, stop, read logs, open ports.")
                    FeatureLine(symbol: SidebarItem.images.symbol, title: "Images", text: "Pull new images and clear out old ones.")
                    FeatureLine(symbol: SidebarItem.volumes.symbol, title: "Volumes", text: "See where your data lives.")
                    FeatureLine(symbol: SidebarItem.networks.symbol, title: "Networks", text: "Connect containers to each other.")
                }
            }
        case 2:
            OnboardingCard(symbol: "command", title: "Shortcuts and gestures",
                           text: "Cove also lives in the menu bar, so the VM is one click away.") {
                VStack(alignment: .leading, spacing: 10) {
                    FeatureLine(symbol: "number", title: "⌘1 – ⌘4", text: "Switch screens.")
                    FeatureLine(symbol: "magnifyingglass", title: "⌘F", text: "Search the current list.")
                    FeatureLine(symbol: "play", title: "⌥⌘S  ·  ⌥⌘.", text: "Start or stop the VM.")
                    FeatureLine(symbol: "hand.draw", title: "Two-finger swipe", text: "On the sidebar: switch profiles. Swipe left past the last one to make a new profile.")
                }
            }
        default:
            OnboardingCard(symbol: "cpu", title: "Set up your Default profile",
                           text: "A profile is a Colima VM. Most people need just one.") {
                DefaultProfileSetup()
            }
        }
    }
}

/// One card: icon, title, text, then its own content.
private struct OnboardingCard<Content: View>: View {
    let symbol: String?
    let title: String
    let text: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: Brand.Metrics.sheetSpacing) {
            Group {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 34, weight: .medium))
                        .foregroundStyle(Brand.icon)
                        .frame(width: 64, height: 64)
                        .background(Brand.iconTile, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                } else {
                    Image(nsImage: AppIconArt.image(size: 128)).resizable().frame(width: 88, height: 88)
                }
            }
            .accessibilityHidden(true)
            Text(title).font(.title.weight(.semibold))
            Text(text)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 400)
            content
        }
        .padding(.horizontal, 40)
        .padding(.vertical, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// White icon, bold title, secondary text.
private struct FeatureLine: View {
    let symbol: String
    let title: String
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Brand.icon)
                .frame(width: Brand.Metrics.sidebarIconBox)
            (Text(title).fontWeight(.semibold) + Text("  ") + Text(text).foregroundStyle(.secondary))
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: 420, alignment: .leading)
    }
}

/// Clickable page dots; the current page is a wider lime capsule.
private struct PageDots: View {
    let count: Int
    let current: Int
    let select: (Int) -> Void

    var body: some View {
        HStack(spacing: 8) {
            ForEach(0..<count, id: \.self) { i in
                Button { select(i) } label: {
                    Capsule()
                        .fill(i == current ? AnyShapeStyle(Brand.selection) : AnyShapeStyle(.tertiary))
                        .frame(width: i == current ? 18 : 8, height: 8)
                        .frame(minHeight: 16)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Card \(i + 1) of \(count)")
                .accessibilityAddTraits(i == current ? .isSelected : [])
            }
        }
        .animation(.snappy, value: current)
    }
}

/// Last card. Depends on Colima: install it first; the Default profile is running (all set);
/// it exists but is stopped (start it); or it does not exist (choose resources, create and start).
private struct DefaultProfileSetup: View {
    @Environment(AppModel.self) private var model
    @State private var cpus = 2
    @State private var memory = 4
    @State private var disk = 60
    @State private var copied = false

    private static let maxCPUs = ProcessInfo.processInfo.activeProcessorCount
    private static let maxMemory = max(2, Int(ProcessInfo.processInfo.physicalMemory >> 30) - 2)

    private var defaultProfile: ColimaProfile? { model.profiles.first { $0.name == "default" } }
    private var defaultIsSelected: Bool { model.selectedProfile == "default" }

    var body: some View {
        VStack(spacing: 14) {
            if model.vmState != .notInstalled {
                ProfileAvatar(name: "default", status: model.avatarStatus(for: "default"), size: 44)
            }
            content
        }
        .frame(maxWidth: 420)
    }

    @ViewBuilder private var content: some View {
        Group {
            if model.vmState == .notInstalled {
                install
            } else if let p = defaultProfile, p.isRunning {
                status("checkmark.circle.fill", "You're all set", "The Default profile is running.")
            } else if defaultIsSelected && model.vmState == .starting {
                starting
            } else if defaultProfile != nil {
                VStack(spacing: 12) {
                    Text("The Default profile exists but is not running.").foregroundStyle(.secondary)
                    Button("Start Default") { model.selectedProfile = "default"; model.start() }
                        .buttonStyle(.borderedProminent).controlSize(.large)
                    errorLine
                }
            } else {
                create
            }
        }
    }

    private var create: some View {
        VStack(spacing: 12) {
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                stepper("CPUs", value: $cpus, range: 1...Self.maxCPUs, unit: "")
                stepper("Memory", value: $memory, range: 1...Self.maxMemory, unit: "GB")
                stepper("Disk", value: $disk, range: 10...500, step: 10, unit: "GB")
                GridRow {
                    Text("Runtime").foregroundStyle(.secondary)
                    Text("Docker")
                }
            }
            Button {
                model.selectedProfile = "default"
                model.start(options: ColimaStartOptions(cpus: cpus, memoryGiB: memory, diskGiB: disk, runtime: "docker"))
            } label: {
                Label("Create & Start Default", systemImage: "play.fill")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(model.vmState.isBusy)
            Text("The first start downloads a VM image and can take a few minutes.")
                .font(Brand.Typography.fieldNote).foregroundStyle(.secondary)
            errorLine
        }
    }

    private func stepper(_ title: String, value: Binding<Int>, range: ClosedRange<Int>, step: Int = 1, unit: String) -> some View {
        GridRow {
            Text(title).foregroundStyle(.secondary)
            Stepper(value: value, in: range, step: step) {
                Text(unit.isEmpty ? "\(value.wrappedValue)" : "\(value.wrappedValue) \(unit)").monospacedDigit()
            }
        }
    }

    private var starting: some View {
        VStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text("Starting Default…").font(.headline)
            Text(model.startLog.last ?? "Preparing the VM…")
                .font(Brand.Typography.codeSmall).foregroundStyle(.secondary)
                .lineLimit(2).truncationMode(.middle)
        }
    }

    private var install: some View {
        VStack(spacing: 10) {
            Text("Colima is not installed. Install it with Homebrew:").foregroundStyle(.secondary)
            Text(VMUnavailableView.installCommand)
                .font(Brand.Typography.code)
                .textSelection(.enabled)
                .padding(.horizontal, Brand.Metrics.fieldPaddingH)
                .padding(.vertical, Brand.Metrics.fieldPaddingV)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: Brand.Metrics.cornerRadius))
            HStack {
                Button {
                    Clipboard.copy(VMUnavailableView.installCommand)
                    flashCopied($copied)
                } label: { Label("Copy Command", systemImage: copied ? "checkmark" : "doc.on.doc") }
                Button { Task { await model.refresh() } } label: { Label("Check Again", systemImage: "arrow.clockwise") }
            }
            .fixedSize()
        }
    }

    private func status(_ symbol: String, _ title: String, _ text: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 28)).foregroundStyle(Brand.selectionText)
            Text(title).font(.headline)
            Text(text).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var errorLine: some View {
        if let error = model.lastError {
            Label(error, systemImage: "exclamationmark.triangle.fill")
                .font(.callout).foregroundStyle(.red)
                .lineLimit(3).textSelection(.enabled)
        }
    }
}
