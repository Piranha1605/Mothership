import AppKit
import Combine
import Foundation
import KIFinderKit
import SwiftUI
import TagwerkKit

/// Was die Menüleiste anzeigen muss. Das App-Objekt beobachtet es.
final class MenuState: ObservableObject {
    static let shared = MenuState()
    @Published var showsRightColumn = true
    @Published var ansicht: KalenderAnsicht = .monat
    @Published var zeigeErledigte = false
    @Published var gewaehlteAufgabeErledigt = false
    /// S-047: „Ganzen Mac durchsuchen“ läuft; der Menüpunkt heißt dann „Durchsuchen stoppen“.
    @Published var ganzerMacLaeuft = false
    /// S-067: Gehe zu > Zurück und Vor auf der Seite Wiki.
    @Published var wikiKannZurueck = false
    @Published var wikiKannVor = false
    /// S-069: Bearbeiten > Seite bearbeiten / Fertig.
    @Published var wikiBearbeitet = false
    @Published var wikiKannBearbeiten = false
    /// S-074: ein Wiki ist gelesen (Gehe zu > Schnell öffnen …).
    @Published var wikiBereit = false
    /// S-077: die gewählte Wiki-Seite ist als Lesezeichen angeheftet (Titel des Menüpunkts).
    @Published var wikiAngeheftet = false
    @Published var wikiKannAnheften = false
    /// S-078: die Mitte der Seite Wiki zeigt den Graphen.
    @Published var wikiGraphOffen = false
    @Published var wikiGraphUmgebung = false
    /// S-079: Ablage > Versionen … geht (Wiki-Seite gewählt, nicht im Editor).
    @Published var wikiKannVersionen = false
    /// S-080: die gewählte Seite lässt sich zusammenführen (Wiki-Seite, nicht im Editor).
    @Published var wikiDarfPflegen = false
    /// S-085: die gewählte Datei ist eine neue Quelle im Eingang (Ablage > Quellseite anlegen …).
    @Published var wikiNeueQuelle = false
    /// Feintuning 12: die gewählte Wiki-Seite ist der Überblick eines Projekts (Ablage > In Claude Code öffnen).
    @Published var wikiProjekt = false
    /// S-088: rechts steht ein Vorschlag (Übernehmen und Verwerfen im Menü).
    @Published var wikiVorschlagOffen = false
    /// S-082: in den Suchtreffern ist eine Datei gewählt (Ablage > Übersicht).
    @Published var dateiGewaehlt = false
    /// S-071: die Seite Wiki ist offen: ⌘N legt eine Wiki-Seite an, nicht einen Termin.
    @Published var aufWikiseite = false
    /// S-095: die Seite Dateien ist offen: Gehe zu gilt ihren Ordnern (Zurück, Vor, Übergeordneter Ordner, die Orte).
    @Published var aufDateiseite = false
    @Published var dateienKannZurueck = false
    @Published var dateienKannVor = false
    @Published var dateienKannHoch = false
    @Published var dateienEinerGewaehlt = false
    /// S-097: auf der Seite Dateien ist etwas gewählt (Öffnen ⌘O, Übersicht ⌘Y).
    @Published var dateienGewaehlt = false
    /// S-101: auf der Seite Dateien wird kopiert oder bewegt (Ablage > Kopieren abbrechen, ⌥⌘.).
    @Published var dateienUebertraegt = false
    /// S-099: ein Name wird gerade bearbeitet: ⌘↑ und die Kürzel der Orte gehören dem Namensfeld.
    @Published var dateienBenennt = false
    /// S-106: eine CSV-Datei ist als Tabelle offen (⌘S, Zeile hinzufügen, Zeilen löschen).
    @Published var dateienTabelle = false
    /// Feintuning 20: ein Testlauf im Testcenter läuft (Testlauf abbrechen ⌃⌘.).
    @Published var testlaufLaeuft = false
    /// Feintuning 13: eine Text- oder Markdown-Datei ist im Editor offen (⌘S, Exportieren).
    @Published var dateienText = false
    /// Feintuning 13: die offene Datei ist Markdown (Darstellung > Markdown-Vorschau ⌃⌘P).
    @Published var dateienMarkdown = false
    @Published var dateienVorschau = false
    /// Feintuning 13: eine PDF ist mit den PDF-Werkzeugen offen.
    @Published var dateienPDF = false
    /// Feintuning 13: das offene Dokument oder die gewählte Datei lässt sich als PDF oder HTML exportieren.
    @Published var dateienAlsPDF = false
    @Published var dateienAlsHTML = false
    /// S-106: ⌘S sichert das offene Dokument (nicht die Wiki-Seite, nicht den Entwurf): Seite Dateien vorn, Tabelle,
    /// Text oder PDF offen (Feintuning 13).
    var tabelleSichertMitS: Bool { aufDateiseite && (dateienTabelle || dateienText || dateienPDF) && !schreibfensterVorne }
    /// S-097: ⌘Y gehört der Übersicht, wenn in den Suchtreffern oder auf der Seite Dateien eine Datei gewählt ist.
    var uebersichtGeht: Bool { dateiGewaehlt || (aufDateiseite && dateienGewaehlt) }
    /// S-096: Darstellung > Als Symbole / Als Liste.
    @Published var dateienAnsicht: DateienModell.Ansicht = .liste
    /// S-073: die Themen des Wikis für Bearbeiten > Seite verschieben nach.
    @Published var wikiThemen: [WikiThema] = []
    /// S-048: Ablage > „„qwen3:0.6b“ laden“ (⌘D) nennt die gewählte Variante der Seite Laden und geht, wenn sie laden darf.
    @Published var ladenTitel = String(localized: "Variante laden")
    @Published var kannLaden = false
    /// S-048: ein Download läuft: Ablage > Alle Downloads abbrechen geht.
    @Published var laedtHerunter = false
    /// S-049: Darstellung > Laden für … hakt das Programm ab, für das die Seite Laden lädt.
    @Published var ladenFuer = LoadTarget.ollama
    /// S-049: ein Modell von Hugging Face ist gewählt: Ablage > Auf Hugging Face öffnen geht.
    @Published var kannAufHubOeffnen = false
    /// S-057: die Seite E-Mail ist offen. Dann gehören ⇧⌘U und ⇧⌘L der Mail (wie in Apple Mail), sonst den Häkchen der
    /// Notizen (wie in Apples Notizen); so gibt es kein Kürzel zweimal.
    @Published var aufMailseite = false
    /// S-057: die gewählte Mail ist gelesen, markiert; der Menüpunkt nennt das Gegenteil.
    @Published var mailGelesen = true
    @Published var mailMarkiert = false
    @Published var mailGewaehlt = false
    /// S-061: eine oder mehrere Mails gewählt (Archivieren, Löschen) und wohin sie verschoben werden können.
    @Published var mailMehrere = false
    @Published var mailZiele: [(pfad: String, name: String)] = []
    /// S-059: ein Schreibfenster ist das Schlüsselfenster (Senden, Anhang hinzufügen…, Als Entwurf sichern).
    @Published var schreibfensterVorne = false
}

/// Gespeicherte Einstellungen. Test- und Bilderläufe (APP_STORE gesetzt) lesen und schreiben nichts,
/// damit sie die Einstellungen der Person nie berühren.
enum Preferences {
    enum Key: String {
        case startPage = "start.page"
        case rightColumnShown = "rightColumn.shown"
        case settingsTab = "settings.tab"
        case widgets = "start.widgets"
        case internet = "internet.erlaubnisse"
        case wetterOrt = "wetter.ort"
        case rechteSpalte = "rightColumn.inhalt"
        case wetterLetztes = "wetter.letztes"
        case ki = "ki.einstellungen"
        case modelle = "ki.modelle"
        case agenten = "agenten.liste"
        case agentenErgebnisse = "agenten.ergebnisse"
        case morgenAngelegt = "agenten.morgenueberblick"
        /// Agent „Quellen beobachten“: das letzte Ergebnis je Agent und je Agent der Stand (letzte Läufe, Erledigtes).
        case quellenErgebnisse = "agenten.quellen.ergebnisse"
        case quellenStand = "agenten.quellen.stand"
        case schnellAn = "schnell.an"
        case schnellKuerzel = "schnell.kuerzel"
        case connectorRechte = "connector.rechte"
        case postfach = "mail.postfach"
        /// S-054: die Postfächer (seit Version 7); „mail.postfach“ bleibt für ältere Versionen liegen.
        case mailKonten = "mail.konten"
        /// S-055: die zuletzt gelesenen Ordner je Postfach, damit die Seitenleiste sie gleich beim Start zeigt.
        case mailOrdner = "mail.ordner"
        case mailZugeklappt = "mail.zugeklappt"
        case wikiZugeklappt = "wiki.zugeklappt"
        case mailstand = "mail.stand"
        case modelleInfoGezeigt = "modelle.infoGezeigt"
        /// S-066: der Wiki-Ordner (Pfad).
        case wikiOrdner = "wiki.ordner"
        /// S-082: welche Dateien die Suche im Wiki-Ordner liest.
        case dateisuche = "wiki.dateisuche"
        /// S-083: Wiki-Seiten in Spotlight (Standard an).
        case wikiSpotlight = "wiki.spotlight"
        /// S-086: der Schlüssel, mit dem das Lesezeichen „In Mothership“ Artikel ohne Rückfrage in den Eingang legt.
        case artikelSchluessel = "wiki.artikel.schluessel"
        /// Feintuning 2: was der Graph des Wikis zeigt, ausgeblendete und angebundene Ordner.
        case wikiGraph = "wiki.graph"
        /// Feintuning 3: Stil (Standard, Flach) und Erscheinungsbild (Wie System, Hell, Dunkel).
        case stil = "darstellung.stil"
        case erscheinung = "darstellung.erscheinung"
        case farben = "darstellung.farben"
        case systemleiste = "darstellung.systemleiste"
        case schnellauswahl = "chat.schnellauswahl"
        case testcenter = "ki.testcenter"
    }

    static func string(_ key: Key) -> String? {
        Store.isOverridden ? nil : UserDefaults.standard.string(forKey: key.rawValue)
    }

    static func bool(_ key: Key) -> Bool? {
        Store.isOverridden ? nil : UserDefaults.standard.object(forKey: key.rawValue) as? Bool
    }

    static func save(_ value: Any, for key: Key) {
        guard !Store.isOverridden else { return }
        UserDefaults.standard.set(value, forKey: key.rawValue)
    }

    static func entfernen(_ key: Key) {
        guard !Store.isOverridden else { return }
        UserDefaults.standard.removeObject(forKey: key.rawValue)
    }

    /// Ein kleiner Wert als JSON (Wetter-Ort, letztes Wetter); nil, wenn nichts oder Unlesbares gespeichert ist.
    static func json<T: Decodable>(_ key: Key) -> T? {
        guard !Store.isOverridden, let daten = UserDefaults.standard.data(forKey: key.rawValue) else { return nil }
        return try? JSONDecoder().decode(T.self, from: daten)
    }

    static func saveJSON<T: Encodable>(_ value: T, for key: Key) {
        guard let daten = try? JSONEncoder().encode(value) else { return }
        save(daten, for: key)
    }
}

/// Der Befehl „Rechte Spalte ein- oder ausblenden“: ein Name, ein Kürzel, für Menü, Knopf und Prüfungen.
/// Was die rechte Spalte zeigt (S-041).
enum RechteSpalte: String, CaseIterable, Identifiable {
    case info, chat
    var id: Self { self }
    var name: String {
        switch self {
        case .info: String(localized: "Info")
        case .chat: String(localized: "Chat")
        }
    }
}

enum RightColumnCommand {
    static let key: KeyEquivalent = "i"
    static let modifiers: EventModifiers = [.command, .option]
    static let keyEquivalent = "i"
    static let shortcutText = "⌥⌘I"

    static func title(shown: Bool) -> String {
        shown ? String(localized: "Rechte Spalte ausblenden") : String(localized: "Rechte Spalte einblenden")
    }
}

extension Locale {
    /// Die Sprache, in der Mothership schreibt und Daten zeigt: Deutsch oder Englisch, wie der Mac (S-037).
    static var tagwerk: Locale { Textsprache.locale }
}

/// Wie der Kalender die Termine zeigt.
enum KalenderAnsicht: String, CaseIterable, Identifiable {
    case heute, woche, monat

    var id: String { rawValue }

    var titel: String {
        switch self {
        case .heute: String(localized: "Tag")
        case .woche: String(localized: "Woche")
        case .monat: String(localized: "Monat")
        }
    }

    /// Ein Schritt beim Blättern.
    var schritt: (Calendar.Component, Int) {
        switch self {
        case .heute: (.day, 1)
        case .woche: (.day, 7)
        case .monat: (.month, 1)
        }
    }

    var zurueckTitel: String {
        switch self {
        case .heute: String(localized: "Voriger Tag")
        case .woche: String(localized: "Vorige Woche")
        case .monat: String(localized: "Voriger Monat")
        }
    }

    var vorTitel: String {
        switch self {
        case .heute: String(localized: "Nächster Tag")
        case .woche: String(localized: "Nächste Woche")
        case .monat: String(localized: "Nächster Monat")
        }
    }

    /// Das Kürzel im Menü Darstellung: ⌘1, ⌘2, ⌘3.
    var taste: KeyEquivalent {
        switch self {
        case .heute: "1"
        case .woche: "2"
        case .monat: "3"
        }
    }
}

/// Ein wiederkehrender Termin, der gerade auf die Antwort „Nur diesen / Alle folgenden“ wartet.
struct OffeneVerschiebung: Identifiable {
    let termin: Termin
    /// Der Termin mit seinen neuen Zeiten (oder Angaben).
    let ziel: Termin
    let aktion: TerminAktion
    var id: String { termin.id }
}

extension Sperrgrund {
    var text: String {
        switch self {
        case .eingeladen: String(localized: "Zu diesem Termin bist du eingeladen. Verschieben kann ihn nur, wer eingeladen hat.")
        case .kalenderGesperrt: String(localized: "Dieser Kalender lässt sich nicht ändern.")
        }
    }
}

/// Das Hauptfenster (Window „main“) und sein Rückgängig-Verlauf, auch wenn die Einstellungen vorne sind.
enum Hauptfenster {
    static var fenster: NSWindow? {
        NSApp.windows.first { $0.identifier?.rawValue.hasPrefix("main") == true }
            ?? NSApp.mainWindow
    }

    static var undo: UndoManager? { fenster?.undoManager }
}

extension EntwurfFehler {
    var text: String {
        switch self {
        case .titelFehlt: String(localized: "Gib dem Termin einen Titel.")
        case .endeVorBeginn: String(localized: "Das Ende liegt vor dem Beginn.")
        }
    }
}

/// Was mit einem Termin geschah, für den Namen in Rückgängig und für das, was zurückgeschrieben wird.
enum TerminAktion: Equatable {
    case verschieben, bearbeiten

    var name: String { self == .bearbeiten ? String(localized: "Termin bearbeiten") : String(localized: "Termin verschieben") }
}
