import Foundation

/// Eine Nachricht im KI-Chat.
public struct Nachricht: Identifiable, Sendable, Equatable {
    public enum Rolle: Sendable { case person, ki }
    /// Was aus einem Vorschlag wurde (S-025).
    public enum Stand: Sendable, Equatable {
        case offen
        /// Mit der Kennung des angelegten Eintrags.
        case angelegt(String)
        case verworfen
        /// Mit dem Satz aus dem Kalender oder den Aufgaben, warum es nicht ging.
        case fehlgeschlagen(String)
    }
    public let id: UUID
    public let rolle: Rolle
    public var text: String
    public let zeit: Date
    /// Ein Termin oder eine Aufgabe zum Bestätigen, wenn die Person darum gebeten hat.
    public var vorschlag: EintragVorschlag?
    public var stand: Stand = .offen
    /// Eine Überschrift über der Nachricht, wenn sie von einem Agenten kommt („Morgenüberblick“, S-031).
    public var ueberschrift: String?
    /// Die Quellen einer Recherche (S-034).
    public var quellen: [Quelle] = []
    /// S-092: die Wiki-Seiten (Pfade), aus denen eine Antwort von „Wiki fragen“ stammt.
    public var belege: [String] = []
    /// S-092: die Frage zu einer Antwort der KI aus dem Wiki (für „Als Seite sichern“); nil ohne KI-Antwort.
    public var wikiFrage: String?
    /// S-107: die Dateien (Namen), die die KI für diese Antwort gelesen hat.
    public var gelesen: [String] = []

    public init(id: UUID = UUID(), rolle: Rolle, text: String, zeit: Date = .now, vorschlag: EintragVorschlag? = nil,
                ueberschrift: String? = nil) {
        self.id = id
        self.rolle = rolle
        self.text = text
        self.zeit = zeit
        self.vorschlag = vorschlag
        self.ueberschrift = ueberschrift
    }
}

/// Was beim Antworten schiefgehen kann, in Worten für die Person.
public enum KIFehler: Error, Equatable {
    /// Der Chat ist für das Modell zu lang geworden.
    case zuLang
    case anderer
    /// Das eigene KI-Programm auf diesem Mac antwortet nicht (S-028).
    case programmAntwortetNicht
    /// Das Programm läuft, kennt das gewählte Modell aber nicht mehr.
    case modellFehlt
    /// S-087: Claude Code fehlt, antwortet nicht oder meldet einen Fehler (nicht angemeldet, Grenze des Abos erreicht …).
    case claudeAntwortetNicht
    /// S-087: „Claude über dein Abo“ ist aus (oder „Claude“ darf unter Einstellungen > Internet nicht hinaus).
    case claudeAus
    /// S-087: die Anfrage enthält etwas, das nie zu Claude geht (`Cloudsperre`); der Satz sagt, was.
    case nichtFuerClaude(String)

    public var satz: String {
        switch self {
        case .zuLang: String(localized: "Dieser Chat ist zu lang geworden. Beginne einen neuen Chat.")
        case .anderer: String(localized: "Die KI konnte nicht antworten. Versuch es noch einmal.")
        case .modellFehlt: String(localized: "Dieses Modell gibt es in deinem KI-Programm nicht mehr. Prüfe in den Einstellungen unter KI die Verbindung und wähle ein anderes.")
        case .programmAntwortetNicht: String(localized: "Dein KI-Programm antwortet nicht. Läuft es noch? Sonst wähle in den Einstellungen unter KI ein anderes Modell.")
        case .claudeAntwortetNicht: String(localized: "Claude antwortet nicht. Ist Claude Code installiert und angemeldet? Sieh unter Einstellungen > KI nach.")
        case .claudeAus: String(localized: "Claude ist ausgeschaltet. Du kannst es unter Einstellungen > KI einschalten oder ein anderes Modell wählen.")
        case .nichtFuerClaude(let satz): satz
        }
    }
}

/// Wer antwortet: die Apple-KI, im Prüfmodus eine Test-KI. Liefert die Antwort Stück für Stück, jedes Mal den
/// ganzen bisherigen Text. `neuerChat` beginnt eine neue Sitzung mit `anweisungen`; sonst gilt der Rahmen des Chats
/// weiter, damit die KI sich an das Gesagte erinnert.
@MainActor
public protocol KIAnbieter: AnyObject {
    func antworten(frage: String, anweisungen: String, neuerChat: Bool) -> AsyncThrowingStream<String, Error>
    /// Liest aus einem Satz, ob die Person einen Termin oder eine Aufgabe anlegen möchte (S-025).
    func erkennen(_ satz: String, jetzt: Date) async throws -> Erkennung
    /// Liest aus einer Notiz, was zu tun ist (S-026); die Art jeder Erkennung ist „aufgabe“.
    func aufgabenLesen(_ notiz: String, jetzt: Date) async throws -> [Erkennung]
    /// Zeichnet aus einer Anfrage (`DiagrammKI.anfrage`) ein Diagramm als Mermaid-Text (S-027); geprüft wird danach.
    func diagrammZeichnen(_ anfrage: String) async throws -> String
}

/// Ein Strom von Antwortstücken aus einer Arbeit; bricht die Person ab, endet die Arbeit mit.
public func antwortStrom(_ arbeit: @escaping @MainActor (AsyncThrowingStream<String, Error>.Continuation) async throws -> Void)
    -> AsyncThrowingStream<String, Error> {
    AsyncThrowingStream { fortsetzung in
        let aufgabe = Task { @MainActor in
            do {
                try await arbeit(fortsetzung)
                fortsetzung.finish()
            } catch {
                fortsetzung.finish(throwing: error)
            }
        }
        fortsetzung.onTermination = { _ in aufgabe.cancel() }
    }
}

/// Was die KI braucht, um „morgen“ oder „Freitag“ in ein Datum zu übersetzen.
public enum Erkennungsrahmen {
    public static func anweisungen(jetzt: Date, kalender: Calendar = Monatsraster.kalender()) -> String {
        """
        Du liest aus einem Satz, ob jemand einen Termin oder eine Aufgabe anlegen möchte.
        Termin: etwas zu einer Zeit an einem Tag (Treffen, Arzt, Anruf um …). Aufgabe: etwas zu erledigen, auch mit „bis“.
        Ist es eine Frage oder etwas anderes, ist die Art „keins“.
        Der Titel ist kurz und enthält weder Datum noch Uhrzeit noch Wörter wie „dringend“.
        \(datumszeilen(jetzt: jetzt, kalender: kalender))
        Schreib das Datum als JJJJ-MM-TT und die Uhrzeit als HH:MM; fehlt etwas, lass es leer.
        \(Textsprache.antwortSprache) Nur der Titel folgt dieser Sprache: die Art bleibt „termin“, „aufgabe“ oder „keins“, die Dringlichkeit „keine“, „niedrig“, „mittel“ oder „hoch“.
        """
    }

    /// „Heute ist Freitag 2026-11-27. Es ist 08:00 Uhr. Die nächsten Tage: …“: so versteht die KI „morgen“ und „Freitag“.
    public static func datumszeilen(jetzt: Date, kalender: Calendar = Monatsraster.kalender()) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.calendar = kalender
        f.timeZone = kalender.timeZone
        f.dateFormat = "EEEE yyyy-MM-dd"
        let uhr = DateFormatter()
        uhr.locale = Locale(identifier: "de_DE")
        uhr.timeZone = kalender.timeZone
        uhr.dateFormat = "HH:mm"
        let heute = kalender.startOfDay(for: jetzt)
        let tage = (0..<14).compactMap { kalender.date(byAdding: .day, value: $0, to: heute) }.map { f.string(from: $0) }
        return "Heute ist \(tage[0]). Es ist \(uhr.string(from: jetzt)) Uhr. Die nächsten Tage: \(tage.dropFirst().joined(separator: ", "))."
    }
}

/// Was die KI zu Beginn eines Chats über Mothership erfährt.
public enum Chatkontext {
    /// So viele offene Aufgaben kommen mit, die dringendsten zuerst: mehr fasst das Modell auf dem Mac nicht gut.
    public static let aufgabenGrenze = 30
    /// So viele Tage Termine kommen mit, ab heute.
    public static let tage = 7

    /// Der Zeitraum der Termine für den Rahmen.
    public static func zeitraum(jetzt: Date, kalender: Calendar = Monatsraster.kalender()) -> DateInterval {
        let heute = kalender.startOfDay(for: jetzt)
        return DateInterval(start: heute, end: kalender.date(byAdding: .day, value: tage, to: heute) ?? heute)
    }

    public static func anweisungen(jetzt: Date, termine: [Termin], aufgaben: [Aufgabe], sprache: Antwortsprache,
                                   kalender: Calendar = Monatsraster.kalender()) -> String {
        func format(_ muster: String) -> DateFormatter {
            let f = DateFormatter()
            f.locale = Locale(identifier: "de_DE")
            f.calendar = kalender
            f.timeZone = kalender.timeZone
            f.dateFormat = muster
            return f
        }
        let tagLang = format("EEEE, d. MMMM yyyy"), tag = format("EEEE, d. MMMM"), zeit = format("HH:mm")
        var zeilen = [
            "Du bist die KI in Mothership, einem Programm für Termine, Aufgaben und Notizen. Du läufst nur auf diesem Mac.",
            sprache.wirksam == .deutsch
                ? "Antworte auf Deutsch, kurz und freundlich, ohne Fachwörter. Erfinde keine Termine oder Aufgaben; wenn du etwas nicht weißt, sag es."
                : "Answer in English, briefly and kindly, without jargon. Never invent appointments or tasks; if you do not know, say so.",
            "Heute ist \(tagLang.string(from: jetzt)), \(zeit.string(from: jetzt)) Uhr.",
            "",
            "Termine der nächsten sieben Tage:",
        ]
        var termineGefunden = false
        let heute = kalender.startOfDay(for: jetzt)
        for versatz in 0..<tage {
            guard let start = kalender.date(byAdding: .day, value: versatz, to: heute) else { continue }
            for t in Monatsraster.termineAm(Monatsraster.tag(start, kalender: kalender), aus: termine) {
                let wann = t.ganztaegig ? "ganztägig" : "\(zeit.string(from: t.beginn))–\(zeit.string(from: t.ende))"
                zeilen.append("- \(tag.string(from: start)): \(wann) \(t.titel)" + (t.ort.isEmpty ? "" : " (Ort: \(t.ort))"))
                termineGefunden = true
            }
        }
        if !termineGefunden { zeilen.append("- keine") }
        zeilen += ["", "Offene Aufgaben:"]
        let offen = aufgaben.filter { !$0.erledigt }.sorted(by: Aufgabenliste.vorher).prefix(aufgabenGrenze)
        for a in offen {
            var teile: [String] = []
            if let faellig = a.faellig {
                teile.append(Aufgabenliste.gruppe(a, jetzt: jetzt, kalender: kalender) == .ueberfaellig
                             ? "überfällig seit \(tag.string(from: faellig))" : "fällig \(tag.string(from: faellig))")
            } else {
                teile.append("ohne Datum")
            }
            if a.dringlichkeit != .keine { teile.append("Dringlichkeit \(a.dringlichkeit.kiWort)") }
            zeilen.append("- \(a.titel) (\(teile.joined(separator: ", ")))")
        }
        if offen.isEmpty { zeilen.append("- keine") }
        return zeilen.joined(separator: "\n")
    }
}
