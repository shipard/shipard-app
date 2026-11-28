import SwiftUI
import WebKit

// `WKWebView`, ne SwiftUI `WebView`: most potřebuje plnou kontrolu nad
// `WKUserContentController` a delegáty navigace, nových oken a stahování
// (#177 D2). WebView vlastní `BrowserModel`, pohled ho jen ukazuje.

#if os(macOS)
struct WebViewContainer: NSViewRepresentable {
    let webView: WKWebView

    func makeNSView(context: Context) -> WKWebView {
        webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {}
}
#else
struct WebViewContainer: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> WKWebView {
        webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
#endif
