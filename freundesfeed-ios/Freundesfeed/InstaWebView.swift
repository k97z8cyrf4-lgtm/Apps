import SwiftUI
import WebKit

/// Bindet die (langlebige) WebView des `WebViewStore` in SwiftUI ein.
struct InstaWebView: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> WKWebView {
        webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
