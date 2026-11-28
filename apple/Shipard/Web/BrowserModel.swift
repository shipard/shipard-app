import Foundation
import Observation
import ShipardKit
import WebKit

/// Stránku se nepodařilo načíst (server nedostupný, bez sítě).
struct LoadFailure: Equatable {
    let url: URL?
    let message: String
}

/// Stažený soubor čekající na list sdílení (iPad, iPhone).
struct SharedFile: Identifiable, Equatable {
    let id = UUID()
    let url: URL
}

/// Jedno okno (nebo list) s WebView.
@MainActor
@Observable
final class BrowserModel: Identifiable {
    let id = UUID()
    let webView: WKWebView
    /// Okno, které si vyžádala stránka — nezapisuje posledně navštívenou adresu.
    let isPopup: Bool

    private(set) var title = ""
    private(set) var canGoBack = false
    private(set) var canGoForward = false
    var loadFailure: LoadFailure?
    var dialog: WebDialog?
    var showsSettings = false
    /// List s oknem vyžádaným stránkou (iPad, iPhone).
    var popup: BrowserModel?
    var sharedFile: SharedFile?

    /// Dodává pohled: otevření dalšího okna (macOS) a zavření tohoto.
    @ObservationIgnored var openWindow: ((BrowserRoute) -> Void)?
    @ObservationIgnored var closeWindow: (() -> Void)?

    @ObservationIgnored let app: AppModel
    @ObservationIgnored private var coordinator: WebCoordinator?
    @ObservationIgnored private var observations: [NSKeyValueObservation] = []

    /// Nové okno na adrese.
    convenience init(app: AppModel, initialURL: URL) {
        self.init(app: app, webView: WKWebView(frame: .zero, configuration: app.makeConfiguration()), isPopup: false)
        load(initialURL)
    }

    /// Okno pro WebView, které WebKit vytvořil pro `window.open`.
    convenience init(app: AppModel, adopting webView: WKWebView) {
        self.init(app: app, webView: webView, isPopup: true)
    }

    private init(app: AppModel, webView: WKWebView, isPopup: Bool) {
        self.app = app
        self.webView = webView
        self.isPopup = isPopup

        let coordinator = WebCoordinator(model: self)
        self.coordinator = coordinator
        webView.navigationDelegate = coordinator
        webView.uiDelegate = coordinator
        webView.allowsBackForwardNavigationGestures = true
        #if DEBUG
        webView.isInspectable = true
        #endif

        observations = [
            webView.observe(\.title, options: [.initial, .new]) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.refreshState() }
            },
            webView.observe(\.canGoBack, options: [.new]) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.refreshState() }
            },
            webView.observe(\.canGoForward, options: [.new]) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.refreshState() }
            },
            webView.observe(\.url, options: [.new]) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.recordVisited() }
            },
        ]
    }

    private func refreshState() {
        title = webView.title ?? ""
        canGoBack = webView.canGoBack
        canGoForward = webView.canGoForward
    }

    private func recordVisited() {
        guard !isPopup, let url = webView.url else { return }
        app.recordVisited(url)
    }

    // MARK: - Navigace

    func load(_ url: URL) {
        webView.load(URLRequest(url: url))
    }

    func reload() {
        if let failure = loadFailure {
            load(failure.url ?? app.startURL)
        } else if webView.url == nil {
            load(app.startURL)
        } else {
            webView.reload()
        }
    }

    func goBack() {
        webView.goBack()
    }

    func goForward() {
        webView.goForward()
    }

    // MARK: - Zvětšení stránky

    func zoomIn() {
        webView.pageZoom = min(webView.pageZoom * 1.1, 3.0)
    }

    func zoomOut() {
        webView.pageZoom = max(webView.pageZoom / 1.1, 0.5)
    }

    func resetZoom() {
        webView.pageZoom = 1.0
    }

    // MARK: - Okna

    /// Ukáže okno, které si stránka vyžádala: macOS nové okno, jinde list.
    func present(_ popup: BrowserModel) {
        #if os(macOS)
        openWindow?(.popup(app.registerPopup(popup)))
        #else
        popup.closeWindow = { [weak self] in self?.popup = nil }
        self.popup = popup
        #endif
    }

    func close() {
        dialog?.cancel()
        closeWindow?()
    }
}
