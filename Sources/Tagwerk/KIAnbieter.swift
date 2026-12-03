import AppKit
import FoundationModels
import TagwerkKit

/// Apples KI auf diesem Mac. Ein Chat ist eine Sitzung; „Neuer Chat“ beginnt eine neue mit frischem Rahmen.
final class AppleKI: KIAnbieter {
    private var sitzung: LanguageModelSession?

    func antworten(frage: String, anweisungen: String, neuerChat: Bool) -> AsyncThrowingStream<String, Error> {
        if neuerChat || sitzung == nil {
            sitzung = LanguageModelSession(instructions: anweisungen)
        } else if let alt = sitzung, alt.isResponding {
            // Nach „Stopp“ kann die alte Antwort noch laufen: weiter mit dem bisherigen Verlauf in einer frischen Sitzung.
            sitzung = LanguageModelSession(transcript: alt.transcript)
        }
        guard let sitzung else { return AsyncThrowingStream { $0.finish() } }
        return antwortStrom { fortsetzung in
            do {
                for try await teil in sitzung.streamResponse(to: frage) { fortsetzung.yield(teil.content) }
            } catch LanguageModelSession.GenerationError.exceededContextWindowSize {
                throw KIFehler.zuLang
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                throw KIFehler.anderer
            }
        }
    }
}

/// Was Apples KI aus einem Satz liest, in fest vorgegebener Form (S-025).
@Generable
struct ErkennungKI {
    @Guide(description: "termin, aufgabe oder keins", .anyOf(["termin", "aufgabe", "keins"]))
    var art: String
    @Guide(description: "kurzer Titel ohne Datum, Uhrzeit und Dringlichkeit")
    var titel: String
    @Guide(description: "Datum als JJJJ-MM-TT oder leer")
    var datum: String
    @Guide(description: "Uhrzeit als HH:MM oder leer")
    var uhrzeit: String
    @Guide(description: "Dauer in Minuten, 0 wenn nicht genannt")
    var dauerMinuten: Int
    @Guide(description: "Dringlichkeit einer Aufgabe", .anyOf(["keine", "niedrig", "mittel", "hoch"]))
    var dringlichkeit: String
}

/// Was Apples KI aus einer Notiz liest (S-026).
@Generable
struct NotizAufgabeKI {
    @Guide(description: "kurzer Titel, beginnt mit dem, was zu tun ist, ohne Datum")
    var titel: String
    @Guide(description: "Datum als JJJJ-MM-TT oder leer")
    var datum: String
    @Guide(description: "Dringlichkeit", .anyOf(["keine", "niedrig", "mittel", "hoch"]))
    var dringlichkeit: String
}

@Generable
struct NotizAufgabenKI {
    @Guide(description: "die offenen Aufgaben der Notiz", .maximumCount(Notizaufgaben.grenze))
    var aufgaben: [NotizAufgabeKI]
}

extension AppleKI {
    func diagrammZeichnen(_ anfrage: String) async throws -> String {
        let sitzung = LanguageModelSession(instructions: DiagrammKI.anweisungen)
        return try await sitzung.respond(to: anfrage).content
    }

    func aufgabenLesen(_ notiz: String, jetzt: Date) async throws -> [Erkennung] {
        let sitzung = LanguageModelSession(instructions: Notizaufgaben.anweisungen(jetzt: jetzt))
        let gelesen = try await sitzung.respond(to: notiz, generating: NotizAufgabenKI.self).content
        return gelesen.aufgaben.map { Erkennung(art: "aufgabe", titel: $0.titel, datum: $0.datum, dringlichkeit: $0.dringlichkeit) }
    }

    func erkennen(_ satz: String, jetzt: Date) async throws -> Erkennung {
        let sitzung = LanguageModelSession(instructions: Erkennungsrahmen.anweisungen(jetzt: jetzt))
        let e = try await sitzung.respond(to: satz, generating: ErkennungKI.self).content
        return Erkennung(art: e.art, titel: e.titel, datum: e.datum, uhrzeit: e.uhrzeit, dauerMinuten: e.dauerMinuten,
                         dringlichkeit: e.dringlichkeit)
    }
}

/// Im Prüfmodus: antwortet mit festem Text, Wort für Wort, ohne echte KI.
final class TestKI: KIAnbieter {
    var antwort = "Heute stehen drei Termine an: Teamrunde um 9 Uhr, Kunde Meier um 11:30 Uhr und Zahnarzt um 15 Uhr."
    var dauer: Duration = .milliseconds(30)
    /// Der Rahmen, den die Test-KI zuletzt zu Beginn eines Chats bekam.
    private(set) var rahmen = ""
    /// Wie oft ein Chat neu begann.
    private(set) var neueChats = 0
    /// Was die Test-KI aus dem nächsten Satz „liest“; ohne: keins.
    var erkennung: Erkennung?

    /// Was die Test-KI aus der nächsten Notiz „liest“; ohne: nichts. `lesenDauer` hält die Denk-Anzeige für Bilder offen.
    var notizAufgaben: [Erkennung] = []
    var lesenDauer: Duration = .milliseconds(50)
    /// Lässt das nächste Lesen scheitern, wie eine KI, die nicht antworten kann.
    var lesenScheitert = false
    /// Was die Test-KI als Diagramm „zeichnet“ (S-027), und die Anfrage, die sie zuletzt bekam.
    var diagrammAntwort = "flowchart TD\n    k1[\"Anfrage\"]\n    k2[\"Angebot\"]\n    k1 --> k2"
    private(set) var diagrammAnfrage = ""

    func diagrammZeichnen(_ anfrage: String) async throws -> String {
        diagrammAnfrage = anfrage
        try await Task.sleep(for: lesenDauer)
        if lesenScheitert { lesenScheitert = false; throw KIFehler.anderer }
        return diagrammAntwort
    }
    /// Die Notiz, die die Test-KI zuletzt bekam.
    private(set) var gelesen = ""

    func aufgabenLesen(_ notiz: String, jetzt: Date) async throws -> [Erkennung] {
        gelesen = notiz
        try await Task.sleep(for: lesenDauer)
        if lesenScheitert { lesenScheitert = false; throw KIFehler.anderer }
        return notizAufgaben
    }

    func erkennen(_ satz: String, jetzt: Date) async throws -> Erkennung {
        defer { erkennung = nil }
        return erkennung ?? Erkennung(art: "keins", titel: "")
    }

    /// Feintuning 20: eine Antwort je Frage (Testcenter); ohne: immer `antwort`.
    var antwortGeber: ((String) -> String)?

    func antworten(frage: String, anweisungen: String, neuerChat: Bool) -> AsyncThrowingStream<String, Error> {
        if neuerChat {
            rahmen = anweisungen
            neueChats += 1
        }
        let woerter = (antwortGeber?(frage) ?? antwort).split(separator: " ").map(String.init)
        let dauer = dauer
        return antwortStrom { fortsetzung in
            var bisher: [String] = []
            for wort in woerter {
                try await Task.sleep(for: dauer)
                bisher.append(wort)
                fortsetzung.yield(bisher.joined(separator: " "))
            }
        }
    }
}
