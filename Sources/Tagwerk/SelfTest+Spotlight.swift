import AppKit
import CoreSpotlight
import Foundation
import TagwerkKit

/// S-083: Wiki-Seiten in Spotlight (im Prüflauf eine Liste im Speicher, nie der echte Index): eingetragen, nach dem
/// Ausschalten weg, ein Treffer öffnet die Seite.
extension SelfTest {
    private static func spotlightFertig(_ spotlight: WikiSpotlight) async {
        let ende = Date().addingTimeInterval(8)
        while spotlight.arbeitet, Date() < ende { try? await Task.sleep(for: .milliseconds(100)) }
    }

    static func spotlight(model: AppModel) async {
        let wiki = model.wiki
        await wiki.laden()
        let spotlight = wiki.spotlight
        guard let test = spotlight.ziel as? TestSpotlight else { return check("S-083 im Prüflauf nie der echte Spotlight-Index", false) }
        check("S-083 im Prüflauf nie der echte Spotlight-Index", true)
        wiki.spotlightNachfuehren()
        await spotlightFertig(spotlight)
        let seiten = Set(wiki.wiki?.seiten ?? [])
        let pfade = Set(test.eintraege.values.map(\.pfad))
        check("S-083 jede Wiki-Seite steht in Spotlight, nichts anderes", !seiten.isEmpty && pfade == seiten,
              "\(pfade.count) von \(seiten.count)")
        check("S-083 eine Seite im Eingang und Dateien stehen nicht in Spotlight",
              wiki.wiki?.texte["raw/router-handbuch.md"] != nil && !pfade.contains { !$0.hasPrefix("wiki/") })
        let router = test.eintraege.values.first { $0.pfad == "wiki/systeme/router-im-flur.md" }
        check("S-083 ein Eintrag hat Titel, Text ohne Kopfzeile und die eigenen Tags",
              router?.titel == "Router im Flur" && router?.text.contains("title:") == false && router?.tags.contains("netzwerk") == true,
              "\(router?.titel ?? "-"): \(router?.tags.joined(separator: ", ") ?? "-")")
        check("S-083 Einstellungen > Wiki zählt die Seiten", spotlight.anzahl == seiten.count)

        // Ein Treffer in Spotlight: über den Weg, den macOS nimmt (Aktivität mit der Kennung).
        model.sidebar = .startseite
        if let router {
            let aktivitaet = NSUserActivity(activityType: CSSearchableItemActionType)
            aktivitaet.userInfo = [CSSearchableItemActivityIdentifier: router.id]
            _ = AppDelegate().application(NSApplication.shared, continue: aktivitaet, restorationHandler: { _ in })
            try? await Task.sleep(for: .milliseconds(400))
            check("S-083 ein Treffer in Spotlight öffnet die Seite in Mothership", model.sidebar == .wiki && wiki.gewaehlt == router.pfad,
                  "\(String(describing: model.sidebar)) \(wiki.gewaehlt ?? "-")")
        }
        if let ordner = wiki.ordner {
            model.spotlightOeffnen(Wikispotlight.id(ordner: WikiModell.schluessel(ordner), pfad: "wiki/systeme/gibt-es-nicht.md"))
            check("S-083 ein alter Treffer auf eine Seite, die es nicht mehr gibt, sagt es", model.hinweis?.contains("nicht mehr") == true)
            model.hinweis = nil
        }
        model.spotlightOeffnen("/anderes/wiki|wiki/systeme/router-im-flur.md")
        check("S-083 ein Treffer aus einem anderen Wiki-Ordner sagt es", model.hinweis?.contains("anderen Wiki-Ordner") == true)
        model.hinweis = nil

        spotlight.an = false
        await spotlightFertig(spotlight)
        check("S-083 Ausschalten entfernt die Einträge", test.eintraege.isEmpty && spotlight.anzahl == 0)
        wiki.spotlightNachfuehren()
        await spotlightFertig(spotlight)
        check("S-083 ausgeschaltet kommt nichts dazu", test.eintraege.isEmpty)
        spotlight.an = true
        await spotlightFertig(spotlight)
        check("S-083 wieder an: die Seiten sind wieder da", Set(test.eintraege.values.map(\.pfad)) == seiten)
    }
}
