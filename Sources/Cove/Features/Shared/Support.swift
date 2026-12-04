import SwiftUI
import AppKit

enum Pasteboard {
    static func copy(_ string: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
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

/// Bar above a screen's list or table: a search field, then the screen's own controls
/// (sort, filter, refresh, delete …). The window toolbar keeps only the profile picker and
/// the Start / Stop pill. ⌘F focuses the field; Escape clears it.
struct ListHeaderBar<Actions: View>: View {
    @Binding var text: String
    let prompt: String
    @ViewBuilder let actions: Actions
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            searchField
            HStack(spacing: 4) { actions }
                .modifier(PanelControlStyle())
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background {
            // ⌘F: focus the field.
            Button("Find") { focused = true }
                .keyboardShortcut("f", modifiers: .command)
                .frame(width: 0, height: 0).opacity(0).accessibilityHidden(true)
        }
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(prompt, text: $text)
                .textFieldStyle(.plain)
                .focused($focused)
                .onExitCommand { text = "" }
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Clear search")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .modifier(SearchFieldBackground())
    }
}

/// Icon-only controls; Liquid Glass circles on macOS 26.
struct PanelControlStyle: ViewModifier {
    var size: ControlSize = .large
    func body(content: Content) -> some View {
        let base = content
            .labelStyle(.iconOnly)
            .toggleStyle(.button)
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .controlSize(size)
        if #available(macOS 26, *) {
            base.buttonStyle(.glass).buttonBorderShape(.capsule)
        } else {
            base.buttonStyle(.borderless)
        }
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
            button.buttonStyle(.glassProminent)
        } else {
            button
        }
    }
}
