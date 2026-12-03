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
