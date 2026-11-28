import SwiftUI

/// Příkazy menu (#177 U52): na macOS menu Zobrazení, na iPadu menu lišta —
/// tam navíc vstup do Nastavení, kde je i O aplikaci.
struct BrowserCommands: Commands {
    @FocusedValue(\.browser) private var browser

    var body: some Commands {
        CommandGroup(after: .toolbar) {
            Button("Načíst znovu") { browser?.reload() }
                .keyboardShortcut("r")
                .disabled(browser == nil)
            Button("Zpět") { browser?.goBack() }
                .keyboardShortcut("[")
                .disabled(browser?.canGoBack != true)
            Button("Vpřed") { browser?.goForward() }
                .keyboardShortcut("]")
                .disabled(browser?.canGoForward != true)

            Divider()

            Button("Skutečná velikost") { browser?.resetZoom() }
                .keyboardShortcut("0")
                .disabled(browser == nil)
            Button("Zvětšit") { browser?.zoomIn() }
                .keyboardShortcut("+")
                .disabled(browser == nil)
            Button("Zmenšit") { browser?.zoomOut() }
                .keyboardShortcut("-")
                .disabled(browser == nil)

            Divider()
        }

        #if !os(macOS)
        CommandGroup(replacing: .appSettings) {
            Button("Nastavení…") { browser?.showsSettings = true }
                .keyboardShortcut(",")
                .disabled(browser == nil)
        }
        #endif
    }
}
