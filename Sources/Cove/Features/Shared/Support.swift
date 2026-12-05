import SwiftUI
import AppKit

enum Pasteboard {
    static func copy(_ string: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
    }
}

/// Shown in place of a list whose first load failed, with a way to retry.
struct LoadFailedView: View {
    let what: String
    let message: String
    let retry: () async -> Void
    @State private var retrying = false

    var body: some View {
        ContentUnavailableView {
            Label("Could Not Load \(what)", systemImage: "exclamationmark.triangle")
        } description: {
            Text(message).textSelection(.enabled)
        } actions: {
            Button {
                retrying = true
                Task { await retry(); retrying = false }
            } label: {
                if retrying { ProgressView().controlSize(.small) } else { Text("Try Again") }
            }
            .disabled(retrying)
        }
    }
}

/// Title and one-line explanation at the top of a sheet.
struct SheetHeader: View {
    let title: String
    var subtitle: String?
    var systemImage: String?

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 22, weight: .regular))
                    .foregroundStyle(.tint)
                    .frame(width: 32, height: 32)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.title3.weight(.semibold))
                if let subtitle {
                    Text(subtitle).font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

/// Cancel-type button in a sheet footer: neutral text. The app tint would otherwise colour
/// its label lime, so it reads like a link next to the lime default button.
struct SecondarySheetButton: ViewModifier {
    func body(content: Content) -> some View { content.tint(nil) }
}

/// Bar above a screen's list or table: a search field, then the screen's own controls
/// (sort, filter, refresh, delete …). The window toolbar keeps only the profile picker and
/// the Start / Stop pill. ⌘F focuses the field; Escape clears it.
struct ListHeaderBar<Actions: View>: View {
    @Binding var text: String
    let prompt: String
    @ViewBuilder let actions: Actions
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: Brand.Metrics.barSpacing) {
            SearchField(text: $text, prompt: prompt, focused: $focused)
            Spacer(minLength: 0)
            HStack(spacing: 4) { actions }
                .modifier(PanelControlStyle())
        }
        .padding(.horizontal, Brand.Metrics.barPaddingH)
        .padding(.vertical, Brand.Metrics.barPaddingV)
        .background {
            // ⌘F: focus the field.
            Button("Find") { focused = true }
                .keyboardShortcut("f", modifiers: .command)
                .frame(width: 0, height: 0).opacity(0).accessibilityHidden(true)
        }
    }
}

/// Capsule search / filter field used by every list header and the log filter.
/// Escape clears it; a clear button appears while it has text.
struct SearchField: View {
    @Binding var text: String
    let prompt: String
    var systemImage = "magnifyingglass"
    var focused: FocusState<Bool>.Binding?

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: systemImage).foregroundStyle(.secondary)
                .frame(width: Brand.Metrics.controlIcon)
            field
                .textFieldStyle(.plain)
                .onExitCommand { text = "" }
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Clear")
                    .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, Brand.Metrics.fieldPaddingH)
        .padding(.vertical, Brand.Metrics.fieldPaddingV)
        .modifier(SearchFieldBackground())
        // Stop at a readable width on wide windows; the bar's Spacer keeps buttons on the right.
        .frame(maxWidth: Brand.Metrics.searchMaxWidth)
    }

    @ViewBuilder private var field: some View {
        if let focused {
            TextField(prompt, text: $text).focused(focused)
        } else {
            TextField(prompt, text: $text)
        }
    }
}

/// Icon-only controls; Liquid Glass capsules on macOS 26. Every symbol sits in the same
/// square box so capsules have one height whatever the symbol's shape. The glass stays
/// neutral: the app-wide lime tint would otherwise fill every enabled capsule, which looks
/// like an "on" state. Toggles that are on opt back in (see `HeaderToggle`).
struct PanelControlStyle: ViewModifier {
    var size: ControlSize = .large
    func body(content: Content) -> some View {
        let base = content
            .labelStyle(FixedIconLabelStyle())
            .toggleStyle(.button)
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .controlSize(size)
        if #available(macOS 26, *) {
            base.buttonStyle(.glass).buttonBorderShape(.capsule).tint(nil)
        } else {
            base.buttonStyle(.borderless)
        }
    }
}

/// Icon-only pull-down menu in a list header. `Menu` ignores the glass button style and
/// draws a smaller bezel, so this draws the same capsule as the buttons beside it.
struct HeaderMenuStyle: ViewModifier {
    func body(content: Content) -> some View {
        let base = content
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .labelStyle(FixedIconLabelStyle())
            .foregroundStyle(.primary)
            .tint(.primary)
        if #available(macOS 26, *) {
            base
                .frame(width: Brand.Metrics.glassControl.width, height: Brand.Metrics.glassControl.height)
                .contentShape(Capsule())
                .glassEffect(.regular.interactive(), in: .capsule)
        } else {
            base.fixedSize()
        }
    }
}

/// Icon only, drawn in a fixed `Brand.Metrics.controlIcon` square; the title stays for VoiceOver.
struct FixedIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        Label {
            configuration.title
        } icon: {
            configuration.icon
                .frame(width: Brand.Metrics.controlIcon, height: Brand.Metrics.controlIcon)
        }
        .labelStyle(.iconOnly)
    }
}

/// Liquid Glass capsule on macOS 26, a plain rounded fill before that.
private struct SearchFieldBackground: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content.glassEffect(.regular, in: .capsule)
        } else {
            content.background(.quaternary, in: Capsule())
        }
    }
}

extension View {
    /// Puts a `ListHeaderBar` (search plus the screen's controls) above this view.
    func listHeader<Actions: View>(text: Binding<String>, prompt: String,
                                   @ViewBuilder actions: () -> Actions) -> some View {
        safeAreaInset(edge: .top, spacing: 0) {
            ListHeaderBar(text: text, prompt: prompt, actions: actions)
        }
    }
}

/// On/off control for the list header bar. Shows a filled (prominent glass) capsule while on,
/// since the plain glass style does not show a toggle's on state.
struct HeaderToggle: View {
    @Binding var isOn: Bool
    let title: String
    let systemImage: String

    var body: some View {
        let button = Button { isOn.toggle() } label: { Label(title, systemImage: systemImage) }
            .accessibilityAddTraits(isOn ? .isSelected : [])
        if #available(macOS 26, *), isOn {
            button.buttonStyle(.glassProminent).tint(Brand.accent)
        } else {
            button
        }
    }
}

/// Vertical divider between two panes that resizes the leading one when dragged.
/// Double-click resets it; VoiceOver can adjust it in 20 pt steps.
struct SplitDivider: View {
    @Binding var width: Double
    let range: ClosedRange<Double>
    let defaultWidth: Double

    @State private var dragStart: Double?
    @State private var cursorPushed = false

    var body: some View {
        Rectangle()
            .fill(.separator)
            .frame(width: 1)
            .frame(maxHeight: .infinity)
            .overlay {
                // Wider invisible grab area centred on the line.
                Color.clear
                    .frame(width: 9)
                    .contentShape(Rectangle())
                    .onHover { setCursor($0) }
                    .gesture(
                        DragGesture(minimumDistance: 1, coordinateSpace: .global)
                            .onChanged { value in
                                let start = dragStart ?? width
                                dragStart = start
                                width = clamp(start + value.translation.width)
                            }
                            .onEnded { _ in
                                dragStart = nil
                                width = clamp(width)
                            }
                    )
                    .onTapGesture(count: 2) { width = clamp(defaultWidth) }
            }
            .onDisappear { setCursor(false) }
            .accessibilityElement()
            .accessibilityLabel("List width")
            .accessibilityValue("\(Int(width)) points")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: width = clamp(width + 20)
                case .decrement: width = clamp(width - 20)
                @unknown default: break
                }
            }
            .help("Drag to resize. Double-click to reset.")
    }

    private func clamp(_ w: Double) -> Double { min(max(w, range.lowerBound), range.upperBound) }

    private func setCursor(_ on: Bool) {
        if on, !cursorPushed { NSCursor.resizeLeftRight.push(); cursorPushed = true }
        if !on, cursorPushed { NSCursor.pop(); cursorPushed = false }
    }
}

/// Press feedback for small icon buttons and rows: a quick spring scale-down while pressed.
/// No movement with Reduce Motion (the press dims instead).
struct PressScaleButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var pressedScale: CGFloat = 0.86

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? pressedScale : 1)
            .opacity(configuration.isPressed && reduceMotion ? 0.6 : 1)
            .animation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.55), value: configuration.isPressed)
    }
}

/// Lime selection used by the sidebar and the lists: a soft rounded fill, half as strong while
/// the window is inactive, and a faint highlight on hover.
struct SelectionFill: View {
    var isSelected: Bool
    var isHovering = false
    @Environment(\.appearsActive) private var appearsActive

    var body: some View {
        RoundedRectangle(cornerRadius: Brand.Metrics.sidebarRowRadius, style: .continuous)
            .fill(isSelected ? Brand.selection.opacity(appearsActive ? 0.2 : 0.1)
                             : (isHovering ? Color.primary.opacity(0.06) : .clear))
    }
}

/// Slim status strip shown under a table (counts, totals).
struct TableFooter: View {
    let text: String
    var body: some View {
        HStack {
            Text(text).font(.callout).foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}

/// Sheet footer with Cancel and a default action.
struct SheetButtons: View {
    let actionTitle: String
    var isEnabled = true
    var cancelTitle = "Cancel"
    let cancel: () -> Void
    let action: () -> Void
    var body: some View {
        HStack {
            Spacer()
            Button(cancelTitle, role: .cancel, action: cancel).keyboardShortcut(.cancelAction)
            Button(actionTitle, action: action).keyboardShortcut(.defaultAction).disabled(!isEnabled)
        }
    }
}
