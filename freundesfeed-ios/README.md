# Freundesfeed – Instagram ohne Doomscrolling (iOS)

Eigene iPhone-App, die das echte Instagram (mobile Website) lädt und das Scrollen begrenzt:

| | Was | Zeit |
|---|---|---|
| ✅ **Frei** | Nachrichten (DMs) und Reels/Posts/Stories, die dir Freunde **per DM schicken** (inkl. Kommentare) | unbegrenzt |
| ⏳ **Limitiert** | Home/For You, Reels-Tab, Explore, Profile, weitergeswipte Reels | **15 min pro Tag** |

- Start immer in den Nachrichten.
- Zeit läuft nur, solange du im limitierten Bereich bist und die App offen ist. Restzeit steht unten bei **Entdecken**.
- 2 min vor Schluss kommt eine Warnung. Danach sperrt der limitierte Bereich bis 0:00 Uhr. DMs und geteilte Reels gehen weiter.
- Fremde Links öffnen sich in Safari. Links, die die offizielle Instagram-App starten würden, sind blockiert.

## IPA holen

Jeder Push auf `freundesfeed-ios/**` baut über GitHub Actions eine **unsignierte** IPA:

- **Releases → „Freundesfeed (neuester Build)“ → `Freundesfeed.ipa`** (Tag `freundesfeed-latest`)
- oder im jeweiligen Actions-Lauf unter *Artifacts*

Danach mit Sideloadly, AltStore o. Ä. signieren und installieren.

## Selbst bauen (macOS)

```sh
brew install xcodegen
cd freundesfeed-ios && xcodegen generate && open Freundesfeed.xcodeproj
```

Tests: `xcodebuild test` (Swift) und `node freundesfeed-ios/tests-js/nav.test.mjs` (nav.js, braucht Playwright).

## Anpassen

- Tageslimit: `UsageTracker.dailyLimit` in `Freundesfeed/UsageTracker.swift`
- Welche Seiten frei/limitiert sind: `Freundesfeed/ZoneRules.swift`

## Aufbau

| Datei | Aufgabe |
|---|---|
| `ZoneRules.swift` | Ordnet jede Seite „frei“ oder „limitiert“ zu. Ein Inhalt gilt als geschickt, wenn er direkt aus einer DM-Unterhaltung geöffnet wurde. |
| `UsageTracker.swift` | Zählt die Tageszeit (monotone Uhr), speichert sie, setzt um 0:00 zurück |
| `WebViewStore.swift` | WebView, Navigation, Sperre bei erreichtem Limit |
| `nav.js` | Meldet Seitenwechsel in Instagram (SPA, `pushState`) an die App |
| `ContentView.swift` | Leiste unten, Restzeit, Hinweise |

## Grenzen

- Die offizielle Instagram-App umgeht das alles. Am besten löschen oder per Bildschirmzeit sperren.
- Die Erkennung beruht auf Instagram-URLs. Ändert Instagram seine Website, muss `ZoneRules.swift` evtl. angepasst werden.
- Neuinstallation oder Vorstellen der Uhr setzt das Tageslimit zurück.
- Mit kostenloser Apple-ID läuft die Signatur nach 7 Tagen ab.
