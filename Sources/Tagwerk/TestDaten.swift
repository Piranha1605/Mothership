import AppKit
import Foundation
import Synchronization
import TagwerkKit

/// Testdaten für Selbsttest, Bilder und Klickprobe (nur mit APP_STORE in /tmp).
/// Termine und Aufgaben, wie die Person sie im Kalender und in den Erinnerungen hat.
/// APP_ACCESS=nieGefragt oder abgelehnt startet mit diesem Zugriff.
@MainActor
enum TestDaten {
    /// „2026-11-28“ im Kalender der App, wie die KI ein Datum schreibt.
    static func isoTag(_ kalender: Calendar) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = kalender.timeZone
        f.dateFormat = "yyyy-MM-dd"
        return f
    }

    static func speicher(zugriff: Zugriff? = nil, antwort: Zugriff = .erlaubt, ohneAufgaben: Bool = false,
                         ohneTermine: Bool = false) -> TestSpeicher {
        let env = ProcessInfo.processInfo.environment["APP_ACCESS"]
        let start = zugriff ?? (env == "nieGefragt" ? .nieGefragt : env == "abgelehnt" ? .abgelehnt : .erlaubt)
        return TestSpeicher(termine: ohneTermine ? [] : termine(), aufgaben: ohneAufgaben ? [] : aufgaben(), zugriff: start, antwortAufFrage: antwort)
    }

    private static func um(_ tage: Int, _ stunde: Int, _ minute: Int = 0) -> Date {
        let heute = Calendar.current.startOfDay(for: .now)
        let tag = Calendar.current.date(byAdding: .day, value: tage, to: heute)!
        return Calendar.current.date(bySettingHour: stunde, minute: minute, second: 0, of: tag)!
    }

    /// Ersatz für das Netz: antwortet sofort mit festen Daten, schickt nichts raus.
    static let transport = TestTransport()

    /// Drei Notizen mit Überschrift, Fett, Liste und Häkchen (S-017).
    /// S-037: Beispieldaten in der Sprache der App, damit englische Bilder englische Einträge zeigen.
    /// Selbsttest und Klickprobe laufen immer auf Deutsch.
    static func e(_ deutsch: String, _ englisch: String) -> String { Textsprache.englisch ? englisch : deutsch }

    static func notizen() -> [NSAttributedString] {
        func notiz(_ teile: [(String, Absatzstil)]) -> NSMutableAttributedString {
            let text = NSMutableAttributedString()
            for (inhalt, stil) in teile {
                let absatz = NSMutableAttributedString(string: inhalt + "\n", attributes: [.font: stil.schrift])
                Textformat.stil(absatz, NSRange(location: 0, length: 0), stil)
                text.append(absatz)
            }
            return text
        }
        let besprechung = notiz([(e("Besprechung Kunde Meier", "Meeting with client Meier"), .titel), (e("Angebot für 2027", "Offer for 2027"), .ueberschrift),
                                 (e("Preise bis Freitag klären, danach Angebot schicken.", "Settle prices by Friday, then send the offer."), .text),
                                 (e("Unterlagen", "Documents"), .unterueberschrift), (e("Preisliste", "Price list"), .text), (e("Muster", "Samples"), .text), (e("Vertrag", "Contract"), .text)])
        Textformat.merkmal(besprechung, (besprechung.string as NSString).range(of: e("bis Freitag", "by Friday")), .fett)
        Textformat.liste(besprechung, (besprechung.string as NSString).range(of: e("Preisliste\nMuster\nVertrag", "Price list\nSamples\nContract")), .haekchen,
                         haekchenBild: Haekchenbild.png(an: false))
        let ideen = notiz([(e("Ideen für 2027", "Ideas for 2027"), .titel), (e("Team-Ausflug im Frühjahr", "Team outing in spring"), .text), (e("Neue Kaffeemaschine", "New coffee machine"), .text),
                           (e("Ablauf für Aufträge", "Order process"), .ueberschrift)])
        Textformat.liste(ideen, (ideen.string as NSString).range(of: e("Team-Ausflug im Frühjahr\nNeue Kaffeemaschine", "Team outing in spring\nNew coffee machine")), .punkte)
        var ablauf = Diagramm(kaesten: [Kasten(id: "k1", text: e("Anfrage", "Inquiry"))])
        let angebot = ablauf.kastenHinzufuegen(text: e("Angebot", "Offer"), unter: "k1")
        ablauf.kastenHinzufuegen(text: e("Auftrag", "Order"), unter: angebot)
        ablauf.kastenHinzufuegen(text: e("Absage", "Rejection"), unter: angebot)
        ideen.append(NSAttributedString(attachment: DiagrammAnhang.anhang(ablauf)))
        ideen.append(NSAttributedString(string: "\n", attributes: [.font: Absatzstil.text.schrift]))
        let einkauf = notiz([(e("Einkauf", "Shopping"), .titel), (e("Brot, Milch, Kaffee", "Bread, milk, coffee"), .text)])
        return [einkauf, ideen, besprechung]
    }

    /// Eine Antwort der Wikipedia-Suche für Selbsttest und Bilder (S-034).
    nonisolated static let wikipedia = #"{"query":{"pages":[{"title":"Kölner Dom","index":1,"extract":"Der Kölner Dom ist eine römisch-katholische Kathedrale in Köln. Mit dem Bau wurde 1248 begonnen; vollendet wurde er 1880.","fullurl":"https://de.wikipedia.org/wiki/K%C3%B6lner_Dom"},{"title":"Gotik","index":2,"extract":"Die Gotik ist eine Epoche der europäischen Architektur.","fullurl":"https://de.wikipedia.org/wiki/Gotik"}]}}"#

    /// Eine Beispiel-Anfrage für Selbsttest und Bilder.
    static let wetterURL = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=53.55&longitude=9.99")!

    /// Schickt die Beispiel-Anfrage durch die Pforte; nil, wenn sie nicht durfte oder scheiterte.
    @discardableResult
    static func wetterAnfrage(_ pforte: Internetpforte) async -> Data? {
        try? await pforte.anfrage(wetterURL, zweck: .wetter, was: "Ort Hamburg")
    }

    /// Antworten von Open-Meteo, wie sie kämen (S-015).
    nonisolated static let vorhersage = """
    {"current":{"time":"2026-11-27T14:00","interval":900,"temperature_2m":4.3,"weather_code":3},
     "daily":{"time":["2026-11-27"],"weather_code":[61],"temperature_2m_max":[6.1],"temperature_2m_min":[-0.6]}}
    """
    nonisolated static let ortssuche = """
    {"results":[{"name":"Hamburg","latitude":53.55073,"longitude":9.99302,"country":"Deutschland","admin1":"Hamburg"},
     {"name":"Hamburg","latitude":42.71589,"longitude":-78.82948,"country":"Vereinigte Staaten","admin1":"New York"}]}
    """

    /// Feste Werte für die Systemanzeige, damit Bilder und Selbsttest den echten Mac nicht zeigen.
    /// Feintuning 14: ein Netzwerk, das gleichmäßig 1,2 MB/s empfängt und 40 KB/s sendet.
    @Sendable nonisolated static func netzzaehler() -> Netzzaehler? {
        let s = Date().timeIntervalSince1970
        return Netzzaehler(empfangen: UInt64(s * 1_200_000), gesendet: UInt64(s * 40_000))
    }

    nonisolated static let systemwerte = Systemwerte(
        platte: Belegung(belegt: 234_500_000_000, gesamt: 512_110_190_592),
        speicher: Belegung(belegt: 11_811_160_064, gesamt: 17_179_869_184), prozessor: .anteil(0.23))

    static let arbeit = Farbe(rot: 0.04, gruen: 0.52, blau: 1.0)
    static let privat = Farbe(rot: 0.2, gruen: 0.72, blau: 0.35)

    static func termine() -> [Termin] {
        var liste: [Termin] = [
            Termin(titel: e("Teamrunde", "Team meeting"), beginn: um(0, 9), ende: um(0, 10), kalender: e("Arbeit", "Work")),
            Termin(titel: e("Kunde Meier, Angebot besprechen", "Client Meier, discuss offer"), beginn: um(0, 11, 30), ende: um(0, 12, 30),
                   ort: e("Büro Hamburg", "Hamburg office"), kalender: e("Arbeit", "Work"), notiz: e("Preise für 2027 mitbringen", "Bring 2027 prices")),
            Termin(titel: e("Zahnarzt", "Dentist"), beginn: um(0, 15), ende: um(0, 16), kalender: e("Privat", "Personal")),
            Termin(titel: e("Jahresgespräch mit der Geschäftsführung und dem Betriebsrat", "Annual review with management and the works council"), beginn: um(1, 10),
                   ende: um(1, 11, 30), kalender: e("Arbeit", "Work"), aenderbar: false, eingeladen: true),
            Termin(titel: e("Wochenplanung", "Weekly planning"), beginn: um(2, 8, 30), ende: um(2, 9), kalender: e("Arbeit", "Work"), wiederkehrend: true),
            Termin(titel: e("Messe", "Trade fair"), beginn: um(3, 0), ende: um(5, 0), ganztaegig: true, kalender: e("Arbeit", "Work")),
            Termin(titel: e("Laufen", "Running"), beginn: um(4, 18), ende: um(4, 19), kalender: e("Privat", "Personal"), wiederkehrend: true),
            // Ein voller Tag, damit die Monatsansicht „+n weitere“ zeigt.
            Termin(titel: e("Bewerbungsgespräch", "Job interview"), beginn: um(1, 16), ende: um(1, 17), kalender: e("Arbeit", "Work")),
            // Überschneidet das Jahresgespräch: Woche und Heute zeigen beide nebeneinander.
            Termin(titel: e("Kurzer Check-in", "Quick check-in"), beginn: um(1, 10, 30), ende: um(1, 11), kalender: e("Privat", "Personal")),
            Termin(titel: e("Rückruf Steuerbüro", "Call back tax office"), beginn: um(1, 8), ende: um(1, 8, 30), kalender: e("Arbeit", "Work")),
            Termin(titel: e("Abstimmung Marketing", "Marketing sync"), beginn: um(1, 13), ende: um(1, 14), kalender: e("Arbeit", "Work")),
            Termin(titel: e("Lieferant anrufen", "Call supplier"), beginn: um(1, 14, 30), ende: um(1, 15), kalender: e("Arbeit", "Work")),
            Termin(titel: e("Elternabend", "Parents' evening"), beginn: um(1, 19), ende: um(1, 20, 30), kalender: e("Privat", "Personal")),
            // S-036: ein Geburtstag und ein Betriebsjubiläum mit eigenem Icon, jedes Jahr.
            Termin(titel: "Lena", beginn: um(6, 0), ende: um(7, 0), ganztaegig: true, kalender: e("Privat", "Personal"),
                   rhythmus: .jaehrlich, art: .geburtstag),
            Termin(titel: e("Tom, 10 Jahre im Betrieb", "Tom, 10 years at the company"), beginn: um(9, 0), ende: um(10, 0), ganztaegig: true, kalender: e("Arbeit", "Work"),
                   rhythmus: .jaehrlich, art: .jubilaeum),
        ]
        for i in liste.indices {
            liste[i].farbe = liste[i].kalender == e("Privat", "Personal") ? privat : arbeit
            liste[i].kalenderID = liste[i].kalender
        }
        return liste
    }

    static func aufgaben() -> [Aufgabe] {
        var liste: [Aufgabe] = [
            Aufgabe(titel: e("Angebot an Kunde Meier schicken", "Send offer to client Meier"), faellig: um(-1, 17), dringlichkeit: .hoch, liste: e("Arbeit", "Work")),
            Aufgabe(titel: e("Rechnung prüfen", "Check invoice"), faellig: um(0, 12), dringlichkeit: .mittel, liste: e("Arbeit", "Work")),
            Aufgabe(titel: e("Bericht lesen", "Read report"), faellig: um(3, 9), liste: e("Arbeit", "Work")),
            Aufgabe(titel: e("Geschenk für Anna besorgen", "Buy a present for Anna"), faellig: um(5, 18), dringlichkeit: .niedrig, liste: e("Privat", "Personal")),
            Aufgabe(titel: e("Ideen für 2027 sammeln", "Collect ideas for 2027"), liste: e("Privat", "Personal")),
        ]
        for i in liste.indices { liste[i].listeID = liste[i].liste }
        return liste
    }
}

/// Das Netz im Prüfmodus: nichts verlässt den Mac. Zählt die Anfragen; `offline` spielt eine fehlende Verbindung.
extension TestDaten {
    /// Ein blaues Banner (PNG, 480 × 120), wie es ein Newsletter aus dem Internet lädt.
    nonisolated static let bild = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAeAAAAB4CAIAAACl9LZYAAABX0lEQVR42u3UMQ0AAAgEsReFOJQzYwOSJlVww6V6ADgoEgAYNAAGDWDQABg0gEEDYNAAGDSAQQNg0AAGDYBBA2DQAAYNgEEDGDQABg1g0AAYNAAGDWDQABg0gEEDYNAAGDSAQQNg0AAGDYBBAxg0AAYNgEEDGDQABg1g0AAYNAAGDWDQABg0gEEDYNAABq0CgEEDYNAABg2AQQMYNAAGDYBBAxg0AAYNYNAAGDQABg1g0AAYNIBBA2DQAAYNgEEDYNAABg2AQQMYNAAGDYBBAxg0AAYNYNAAGDSAQQNg0AAYNIBBA2DQAAYNgEEDYNAABg2AQQMYNAAGDWDQKgAYNAAGDWDQABg0gEEDYNAAGDSAQQNg0AAGDYBBA2DQAAYNgEEDGDQABg1g0AAYNAAGDWDQABg0gEEDYNAAGDSAQQNg0AAGDYBBAxg0AAYNgEEDGDQABg1g0AAYNAAGDfDDAui7d4J/sZPbAAAAAElFTkSuQmCC")!
}

final class TestTransport: Transport {
    private struct Zustand { var offline = false; var dauer: Duration = .milliseconds(50); var anfragen = 0; var ohneWeiterleitung = 0 }
    private let zustand = Mutex(Zustand())

    var offline: Bool {
        get { zustand.withLock { $0.offline } }
        set { zustand.withLock { $0.offline = newValue } }
    }
    /// Wie lange eine Antwort dauert; die Bilder brauchen eine laufende Anfrage.
    var dauer: Duration {
        get { zustand.withLock { $0.dauer } }
        set { zustand.withLock { $0.dauer = newValue } }
    }
    var anfragen: Int { zustand.withLock { $0.anfragen } }
    /// S-057: so viele Anfragen gingen ohne Weiterleitung (Bilder in Mails).
    var ohneWeiterleitung: Int { zustand.withLock { $0.ohneWeiterleitung } }

    nonisolated func ladenOhneWeiterleitung(_ url: URL) async throws -> Data {
        zustand.withLock { $0.ohneWeiterleitung += 1 }
        return try await laden(url)
    }

    /// S-086: Artikel. „weiter.example.com“ leitet zu blog.example.com weiter, „umleitung.example.com“ in das eigene Netz
    /// (nas.local): so prüft der Selbsttest, dass die Pforte jede Weiterleitung sieht und die ins eigene Netz abweist.
    nonisolated func laden(_ url: URL, weiter: @escaping @Sendable (URL) -> Bool) async throws -> Data {
        let ziel: URL? = switch url.host() {
        case "weiter.example.com": URL(string: "https://blog.example.com/switch")
        case "umleitung.example.com": URL(string: "https://nas.local/notizen")
        default: nil
        }
        guard let ziel else { return try await laden(url) }
        guard weiter(ziel) else { throw URLError(.redirectToNonExistentLocation) }
        return try await laden(ziel)
    }

    nonisolated func laden(_ url: URL) async throws -> Data {
        let (offline, dauer) = zustand.withLock { z in
            z.anfragen += 1
            return (z.offline, z.dauer)
        }
        try await Task.sleep(for: dauer)
        if offline { throw URLError(.notConnectedToInternet) }
        switch url.host() {
        case "geocoding-api.open-meteo.com": return Data(TestDaten.ortssuche.utf8)
        case "api.open-meteo.com": return Data(TestDaten.vorhersage.utf8)
        case "de.wikipedia.org", "en.wikipedia.org": return Data(TestDaten.wikipedia.utf8)
        // S-057: Bilder einer Newsletter-Mail aus dem Schein-Postfach („Bilder laden“).
        case "bilder.example.com": return TestDaten.bild
        // S-086: ein Artikel für den Eingang des Wikis (der Knopf im Browser schickt seine Adresse).
        case "blog.example.com": return Data(TestDaten.artikelSeite.utf8)
        default: return Data("{}".utf8)
        }
    }
}
