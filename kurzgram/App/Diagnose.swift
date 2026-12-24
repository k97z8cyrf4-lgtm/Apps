import UIKit
import WebKit

/// Kopiert den Aufbau der aktuellen Seite in die Zwischenablage, um den Filter reparieren zu können.
/// Die Beschreibung entsteht in filter.js und enthält keine Texte, Namen oder Bilder.
@MainActor
enum Diagnose {
    static func copy(from webView: WKWebView, in world: WKContentWorld, nativeShape: String?) async -> String {
        let result = try? await webView.evaluateJavaScript(
            "window.__kg ? window.__kg.diagnose() : null", in: nil, contentWorld: world
        )
        guard let report = result as? String else {
            return "Diagnose nicht möglich, die Seite ist noch nicht geladen."
        }
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        var text = "Kurzgram \(version), iOS \(UIDevice.current.systemVersion)\n\(report)"
        if let nativeShape { text += "\n\nLetzte Antwort im nativen Feed:\n\(nativeShape)" }
        UIPasteboard.general.string = text
        return "Diagnose kopiert. Du kannst sie jetzt einfügen und verschicken."
    }
}
