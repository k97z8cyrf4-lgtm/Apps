# Kurzgram

Private iPhone-App für Instagram ohne Endlos-Scrollen, mit festem Zeitlimit. Sie lädt Instagram-Web und filtert es. Nicht von Instagram, nicht für den App Store.

- Feed nur von Accounts, denen du folgst, immer 10 Posts, dann „Weiter“
- Keine Reels, kein Explore
- 15 Minuten pro Tag, danach bis Mitternacht nur Nachrichten
- Zeit in den Nachrichten zählt nicht mit

## Installieren mit Windows

1. Auf GitHub unter **Actions → Kurzgram** den neuesten grünen Lauf öffnen (dafür angemeldet sein) und **Kurzgram-ipa** herunterladen, dann entpacken.
2. [Sideloadly](https://sideloadly.io) installieren. Es braucht iTunes und iCloud direkt von Apple, nicht aus dem Microsoft Store.
3. iPhone per Kabel anschließen, `Kurzgram.ipa` in Sideloadly ziehen, Apple-ID eingeben, **Start**.
4. Auf dem iPhone:
   - **Einstellungen → Allgemein → VPN & Geräteverwaltung**: deiner Apple-ID vertrauen.
   - **Einstellungen → Datenschutz & Sicherheit → Entwicklermodus**: einschalten und neu starten.
5. Die offizielle Instagram-App löschen, sonst bringt das Limit nichts.

Mit kostenloser Apple-ID läuft die App 7 Tage. Danach Schritt 3 wiederholen, Login und Zeitstand bleiben erhalten.

## Installieren mit Mac

```bash
brew install xcodegen
```

```bash
xcodegen && open Kurzgram.xcodeproj
```

In Xcode unter **Signing & Capabilities** dein Team wählen, iPhone auswählen, starten.

## Nativer Feed (Versuch)

Oben rechts **⋯ → Nativer Feed**. Feed und Stories sind dann in Swift nachgebaut, alles andere bleibt die Website.

- Nur Lesen: Liken, Kommentieren und Profile öffnen die Website
- Angesehene Stories werden nicht als gesehen gemeldet
- Nutzt eine inoffizielle Schnittstelle. **Instagram kann Accounts dafür einschränken oder sperren**, deshalb zuerst mit einem Zweitaccount testen
- Bremst Instagram die Anfragen, schaltet sich der native Feed selbst ab

## Anpassen

Zeitlimit und Posts pro Seite stehen in `App/Limits.swift`. Danach neu bauen und installieren.

## Wenn Instagram etwas ändert

Zeigt die App wieder zu viel oder zu wenig: auf der betroffenen Seite oben rechts **⋯ → Diagnose kopieren**. Der Text beschreibt nur den Aufbau der Seite, ohne Namen, Texte oder Bilder. Damit lässt sich `Web/filter.js` anpassen.

## Tests

| Was | Wo |
|---|---|
| Regeln und Zeitlimit | `Tests/`, läuft im Cloud-Build |
| Filter | `WebTests/`, mit `npm install && npm test` |
