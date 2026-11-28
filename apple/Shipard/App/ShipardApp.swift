import SwiftUI

/// Cíl aplikace je tenký (#177 D35): okna, WebView a nativní obrazovky.
/// Logika — originy, most, identita zařízení, volání serveru — je v ShipardKit.
@main
struct ShipardApp: App {
    static let browserWindowID = "browser"

    /// Aplikace běží jako hostitel testů (`xcodebuild test`).
    static let isRunningTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    @State private var app = AppModel()

    var body: some Scene {
        // Víc oken: ⌘N otevře okno na startovní adrese, `window.open` z povoleného
        // originu okno s předaným WebView (#177 D38).
        WindowGroup(id: Self.browserWindowID, for: BrowserRoute.self) { route in
            if Self.isRunningTests {
                // Hostované testy okno s portálem nepotřebují a nemají sahat na síť.
                Color.clear
            } else {
                BrowserWindow(route: route.wrappedValue)
                    .environment(app)
            }
        }
        .defaultSize(width: 1280, height: 860)
        .commands {
            BrowserCommands()
        }

        #if os(macOS)
        Settings {
            MacSettingsView()
                .environment(app)
        }
        #endif
    }
}

#if os(macOS)
/// Nastavení v menu aplikace (⌘,). O aplikaci je standardní panel macOS.
private struct MacSettingsView: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        SettingsView(openAddress: { url in
            openWindow(id: ShipardApp.browserWindowID, value: BrowserRoute.address(url))
        })
        .frame(width: 520)
        .frame(minHeight: 220)
    }
}
#endif
