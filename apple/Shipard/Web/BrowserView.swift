import SwiftUI

/// Okno prohlížeče: vytvoří si model podle toho, proč se otevřelo.
struct BrowserWindow: View {
    let route: BrowserRoute?

    @Environment(AppModel.self) private var app
    @State private var model: BrowserModel?

    var body: some View {
        ZStack {
            if let model {
                BrowserView(model: model)
            }
        }
        .task {
            if model == nil {
                model = app.browser(for: route)
            }
        }
    }
}

/// WebView s nativními doplňky: chyba načtení, dialogy, na iPadu a iPhonu
/// tlačítko nabídky a listy.
struct BrowserView: View {
    @Bindable var model: BrowserModel

    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        content
            .overlay {
                if let failure = model.loadFailure {
                    LoadErrorView(failure: failure) { model.reload() }
                }
            }
            .webDialog($model.dialog)
            .focusedSceneValue(\.browser, model)
            .onAppear {
                model.openWindow = { route in openWindow(id: ShipardApp.browserWindowID, value: route) }
                if model.closeWindow == nil {
                    model.closeWindow = { dismiss() }
                }
            }
    }

    #if os(macOS)
    private var content: some View {
        WebViewContainer(webView: model.webView)
            .frame(minWidth: 480, minHeight: 360)
            .navigationTitle(model.title.isEmpty ? "Shipard" : model.title)
    }
    #else
    private var content: some View {
        // WebView drží bezpečnou oblast; tlačítko nabídky leží nad ním a jde
        // přetáhnout do jiného rohu, aby nepřekrývalo ovládání webové aplikace.
        WebViewContainer(webView: model.webView)
            .overlay {
                if !model.isPopup {
                    FloatingMenuButton { model.showsSettings = true }
                }
            }
            .background(Color(.systemBackground))
            .sheet(isPresented: $model.showsSettings) {
                SettingsSheet(model: model)
            }
            .sheet(item: $model.popup) { popup in
                PopupSheet(model: popup)
            }
            .sheet(item: $model.sharedFile) { file in
                ShareSheet(url: file.url)
            }
    }
    #endif
}

extension FocusedValues {
    /// Model okna, ke kterému patří příkazy menu.
    @Entry var browser: BrowserModel?
}

// MARK: - Dialogy

private struct WebDialogModifier: ViewModifier {
    @Binding var dialog: WebDialog?
    @State private var text = ""

    private var isPresented: Binding<Bool> {
        Binding(
            get: { dialog != nil },
            set: { presented in
                if !presented {
                    // Zavření bez volby = zrušeno; WebKit odpověď potřebuje vždy.
                    dialog?.cancel()
                    dialog = nil
                }
            }
        )
    }

    func body(content: Content) -> some View {
        content.alert("Shipard", isPresented: isPresented, presenting: dialog) { dialog in
            switch dialog.kind {
            case .alert:
                Button("OK") { dialog.resolve(.confirmed(text: nil)) }
            case .confirm:
                Button("OK") { dialog.resolve(.confirmed(text: nil)) }
                Button("Zrušit", role: .cancel) { dialog.cancel() }
            case .prompt:
                TextField("", text: $text)
                Button("OK") { dialog.resolve(.confirmed(text: text)) }
                Button("Zrušit", role: .cancel) { dialog.cancel() }
            }
        } message: { dialog in
            Text(verbatim: dialog.message)
        }
        .onChange(of: dialog?.id) {
            if case .prompt(let defaultText) = dialog?.kind {
                text = defaultText
            }
        }
    }
}

extension View {
    func webDialog(_ dialog: Binding<WebDialog?>) -> some View {
        modifier(WebDialogModifier(dialog: dialog))
    }
}

// MARK: - iPad a iPhone

#if !os(macOS)
/// Okno, které si vyžádala stránka (`window.open`), jako list.
private struct PopupSheet: View {
    @Bindable var model: BrowserModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            WebViewContainer(webView: model.webView)
                .navigationTitle(model.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Hotovo") { dismiss() }
                    }
                }
        }
        .webDialog($model.dialog)
    }
}

private struct SettingsSheet: View {
    let model: BrowserModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            SettingsView(
                reload: {
                    model.reload()
                    dismiss()
                },
                openAddress: { url in
                    model.load(url)
                    dismiss()
                }
            )
            .navigationTitle("Nastavení")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Hotovo") { dismiss() }
                }
            }
        }
    }
}

/// List sdílení pro stažený soubor.
private struct ShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
#endif
