import SwiftUI
import WebKit

/// Zeigt den WKWebView des Browsers in SwiftUI.
struct WebView: UIViewRepresentable {
    let browser: Browser

    func makeUIView(context: Context) -> WKWebView { browser.webView }

    func updateUIView(_ view: WKWebView, context: Context) {}
}
