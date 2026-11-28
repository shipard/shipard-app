import Foundation
import ShipardKit
import WebKit

#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Delegáti WebView jednoho okna: navigace, nová okna, dialogy a stahování
/// (#177 D38). Rozhodnutí dělá `ShipardKit`, tady se jen provádějí.
@MainActor
final class WebCoordinator: NSObject {
    private weak var model: BrowserModel?
    private let downloads = DownloadHandler()

    init(model: BrowserModel) {
        self.model = model
        super.init()
        downloads.model = model
    }

    private var policy: OriginPolicy? { model?.app.policy }

    static func openExternally(_ url: URL) {
        #if os(macOS)
        NSWorkspace.shared.open(url)
        #else
        UIApplication.shared.open(url)
        #endif
    }
}

// MARK: - Navigace

extension WebCoordinator: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let policy else { return .cancel }
        // Bez cílového rámce jde o nové okno; to posoudí `createWebViewWith`,
        // tady platí pravidla hlavního rámce.
        let isMainFrame = navigationAction.targetFrame?.isMainFrame ?? true

        switch NavigationPolicy.decide(url: navigationAction.request.url, isMainFrame: isMainFrame, policy: policy) {
        case .allow:
            return navigationAction.shouldPerformDownload ? .download : .allow
        case .openInBrowser(let url), .openBySystem(let url):
            Self.openExternally(url)
            return .cancel
        case .cancel:
            return .cancel
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        let disposition = (navigationResponse.response as? HTTPURLResponse)?
            .value(forHTTPHeaderField: "Content-Disposition")
        let download = DownloadPolicy.shouldDownload(
            contentDisposition: disposition,
            canShowMIMEType: navigationResponse.canShowMIMEType
        )
        return download ? .download : .allow
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = downloads
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = downloads
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        model?.loadFailure = nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if let url = webView.url {
            model?.app.pageLoaded(url)
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        let error = error as NSError
        // Zrušená navigace a navigace, ze které se stalo stahování, chyba není.
        if error.domain == NSURLErrorDomain, error.code == NSURLErrorCancelled { return }
        if error.domain == "WebKitErrorDomain", error.code == 102 { return }

        let url = error.userInfo[NSURLErrorFailingURLErrorKey] as? URL ?? webView.url
        model?.loadFailure = LoadFailure(url: url, message: error.localizedDescription)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }
}

// MARK: - Nová okna a dialogy

extension WebCoordinator: WKUIDelegate {
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        guard let model, let policy else { return nil }

        switch NavigationPolicy.decideNewWindow(url: navigationAction.request.url, policy: policy) {
        case .open:
            // Předaná konfigurace je nutná: bez ní nové okno nezná `window.opener`
            // ani adresy `blob:` stránky, která ho otevřela.
            let popupView = WKWebView(frame: .zero, configuration: configuration)
            model.present(BrowserModel(app: model.app, adopting: popupView))
            return popupView
        case .openInBrowser(let url):
            Self.openExternally(url)
            return nil
        case .cancel:
            return nil
        }
    }

    func webViewDidClose(_ webView: WKWebView) {
        model?.close()
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async {
        _ = await ask(.alert, message: message)
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async -> Bool {
        if case .confirmed = await ask(.confirm, message: message) {
            return true
        }
        return false
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptTextInputPanelWithPrompt prompt: String,
        defaultText: String?,
        initiatedByFrame frame: WKFrameInfo
    ) async -> String? {
        if case .confirmed(let text) = await ask(.prompt(defaultText: defaultText ?? ""), message: prompt) {
            return text ?? ""
        }
        return nil
    }

    private func ask(_ kind: WebDialog.Kind, message: String) async -> WebDialog.Answer {
        guard let model else { return .cancelled }
        // Jeden dialog najednou; předchozí bez odpovědi se zruší.
        model.dialog?.cancel()
        return await withCheckedContinuation { continuation in
            model.dialog = WebDialog(kind: kind, message: message) { answer in
                continuation.resume(returning: answer)
            }
        }
    }

    #if os(macOS)
    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo) async -> [URL]? {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.canChooseDirectories = parameters.allowsDirectories
        panel.canChooseFiles = true
        let response = await panel.begin()
        return response == .OK ? panel.urls : nil
    }
    #endif
}

// MARK: - Stahování

/// `WKDownload` (#177 D38): macOS panel Uložit, iPad a iPhone dočasný soubor
/// a list sdílení.
@MainActor
final class DownloadHandler: NSObject, WKDownloadDelegate {
    weak var model: BrowserModel?
    private var destinations: [ObjectIdentifier: URL] = [:]

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String) async -> URL? {
        let filename = DownloadPolicy.safeFilename(suggestedFilename)

        #if os(macOS)
        let panel = NSSavePanel()
        panel.nameFieldStringValue = filename
        panel.canCreateDirectories = true
        guard await panel.begin() == .OK, let url = panel.url else { return nil }
        // Přepsání potvrdil uživatel v panelu; WKDownload do existujícího souboru nezapíše.
        try? FileManager.default.removeItem(at: url)
        #else
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("Downloads", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            return nil
        }
        let url = directory.appendingPathComponent(filename)
        #endif

        destinations[ObjectIdentifier(download)] = url
        return url
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let url = destinations.removeValue(forKey: ObjectIdentifier(download)) else { return }
        #if os(macOS)
        // Kam soubor šel, určil uživatel v panelu Uložit.
        _ = url
        #else
        model?.sharedFile = SharedFile(url: url)
        #endif
    }

    func download(_ download: WKDownload, didFailWithError error: any Error, resumeData: Data?) {
        destinations.removeValue(forKey: ObjectIdentifier(download))
        model?.dialog?.cancel()
        model?.dialog = WebDialog(kind: .alert, message: "Soubor se nepodařilo stáhnout. \(error.localizedDescription)")
    }
}
