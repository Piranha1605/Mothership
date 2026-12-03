import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-038 Schnell anlegen")
struct SchnelleintragTests {
    let kal = Monatsraster.kalender(TimeZone(identifier: "Europe/Berlin")!)
    /// Samstag, 28. November 2026, 13:20.
    var jetzt: Date { um(28, 13, 20) }

    func um(_ t: Int, _ h: Int, _ m: Int = 0, monat: Int = 11, jahr: Int = 2026) -> Date {
        kal.date(from: DateComponents(year: jahr, month: monat, day: t, hour: h, minute: m))!
    }

    @Test("S-038 „Morgen 10 Uhr Zahnarzt“ wird ohne KI ein Termin morgen um 10 Uhr")
    func morgen() {
        let e = Schnelleintrag.lesen("Morgen 10 Uhr Zahnarzt", jetzt: jetzt, kalender: kal)
        #expect(e.titel == "Zahnarzt" && e.tag == um(29, 0) && e.stunde == 10 && e.minute == 0)
        guard case .termin(let t) = Schnelleintrag.vorschlag(e, art: nil, jetzt: jetzt, kalender: kal) else {
            Issue.record("kein Termin"); return
        }
        #expect(t.titel == "Zahnarzt" && t.beginn == um(29, 10) && t.ende == um(29, 11) && !t.ganztaegig)
    }

    @Test("S-038 Uhrzeit und Tag dürfen überall im Satz stehen")
    func reihenfolge() {
        let a = Schnelleintrag.lesen("Zahnarzt übermorgen um 10:30", jetzt: jetzt, kalender: kal)
        #expect(a.titel == "Zahnarzt" && a.tag == um(30, 0) && a.stunde == 10 && a.minute == 30)
        let b = Schnelleintrag.lesen("Elternabend am 3.12. 19 Uhr", jetzt: jetzt, kalender: kal)
        #expect(b.titel == "Elternabend" && b.tag == um(3, 0, monat: 12) && b.stunde == 19)
        // Ein Datum, das dieses Jahr schon vorbei ist, meint das nächste Jahr.
        let c = Schnelleintrag.lesen("Steuer abgeben 31.5.", jetzt: jetzt, kalender: kal)
        #expect(c.titel == "Steuer abgeben" && c.tag == um(31, 0, monat: 5, jahr: 2027))
        let d = Schnelleintrag.lesen("heute 18.30 Uhr Laufen", jetzt: jetzt, kalender: kal)
        #expect(d.titel == "Laufen" && d.tag == um(28, 0) && d.stunde == 18 && d.minute == 30)
    }

    @Test("S-038 Satzzeichen, „am nächsten“ und „Fr.“ für Frau stören nicht")
    func satzzeichen() {
        let a = Schnelleintrag.lesen("Zahnarzt morgen 10 Uhr.", jetzt: jetzt, kalender: kal)
        #expect(a.titel == "Zahnarzt" && a.tag == um(29, 0) && a.stunde == 10)
        #expect(Schnelleintrag.lesen("Zahnarzt am Montag.", jetzt: jetzt, kalender: kal).tag == um(30, 0))
        let b = Schnelleintrag.lesen("Am nächsten Samstag Markt", jetzt: jetzt, kalender: kal)
        #expect(b.titel == "Markt" && b.tag == um(5, 0, monat: 12))
        let c = Schnelleintrag.lesen("Termin mit Fr. Müller", jetzt: jetzt, kalender: kal)
        #expect(c.titel == "Termin mit Fr. Müller" && c.tag == nil)
        let d = Schnelleintrag.lesen("Elternabend 3.12.", jetzt: jetzt, kalender: kal)
        #expect(d.titel == "Elternabend" && d.tag == um(3, 0, monat: 12))
    }

    @Test("S-037 Das kleine Fenster versteht auch Englisch")
    func englisch() {
        let a = Schnelleintrag.lesen("Tomorrow 10am Dentist", jetzt: jetzt, kalender: kal)
        #expect(a.titel == "Dentist" && a.tag == um(29, 0) && a.stunde == 10)
        let b = Schnelleintrag.lesen("Call Anna next Friday at 3:30 pm", jetzt: jetzt, kalender: kal)
        #expect(b.titel == "Call Anna" && b.tag == um(4, 0, monat: 12) && b.stunde == 15 && b.minute == 30)
        let c = Schnelleintrag.lesen("Team lunch on Wed 12pm", jetzt: jetzt, kalender: kal)
        #expect(c.titel == "Team lunch" && c.tag == um(2, 0, monat: 12) && c.stunde == 12)
        let d = Schnelleintrag.lesen("Sun cream kaufen", jetzt: jetzt, kalender: kal)
        #expect(d.tag == um(29, 0))  // großgeschrieben ist „Sun“ der Sonntag; die Vorschau zeigt es vor dem Anlegen
        let e = Schnelleintrag.lesen("buy sun cream today", jetzt: jetzt, kalender: kal)
        #expect(e.titel == "buy sun cream" && e.tag == um(28, 0))
        // Deutsches „am“ nach einer Zahl bleibt, was es ist: „10 Uhr am Montag“.
        let f = Schnelleintrag.lesen("Zahnarzt um 10 am Montag", jetzt: jetzt, kalender: kal)
        #expect(f.titel == "Zahnarzt" && f.stunde == 10 && f.tag == um(30, 0))
    }

    @Test("S-038 Ein Wochentag meint den nächsten solchen Tag, heute eingeschlossen")
    func wochentag() {
        #expect(Schnelleintrag.lesen("Freitag Bericht abgeben", jetzt: jetzt, kalender: kal).tag == um(4, 0, monat: 12))
        #expect(Schnelleintrag.lesen("Samstag Markt", jetzt: jetzt, kalender: kal).tag == um(28, 0))
        #expect(Schnelleintrag.lesen("Mo Teamrunde 9 Uhr", jetzt: jetzt, kalender: kal).tag == um(30, 0))
    }

    @Test("S-038 Ohne Uhrzeit wird es eine Aufgabe; Zahlen im Titel bleiben im Titel")
    func aufgabe() {
        let e = Schnelleintrag.lesen("Morgen 3 Angebote schreiben", jetzt: jetzt, kalender: kal)
        #expect(e.titel == "3 Angebote schreiben" && e.tag == um(29, 0) && e.stunde == nil)
        guard case .aufgabe(let a) = Schnelleintrag.vorschlag(e, art: nil, jetzt: jetzt, kalender: kal) else {
            Issue.record("keine Aufgabe"); return
        }
        #expect(a.titel == "3 Angebote schreiben" && a.faellig == um(29, 0))
        let ohne = Schnelleintrag.lesen("Steuer machen", jetzt: jetzt, kalender: kal)
        #expect(ohne.titel == "Steuer machen" && ohne.tag == nil && ohne.stunde == nil)
        #expect(Schnelleintrag.vorschlag(Schnelleintrag.lesen("   ", jetzt: jetzt, kalender: kal), art: nil,
                                         jetzt: jetzt, kalender: kal) == nil)
    }

    @Test("S-038 Die gewählte Art gilt: Termin ohne Uhrzeit ist ganztägig, ohne Tag zur nächsten vollen Stunde")
    func artGewaehlt() {
        let morgen = Schnelleintrag.lesen("Morgen Messe", jetzt: jetzt, kalender: kal)
        guard case .termin(let t) = Schnelleintrag.vorschlag(morgen, art: .termin, jetzt: jetzt, kalender: kal) else {
            Issue.record("kein Termin"); return
        }
        #expect(t.ganztaegig && t.beginn == um(29, 0) && t.ende == um(30, 0))
        guard case .termin(let jetztGleich) = Schnelleintrag.vorschlag(Schnelleintrag.lesen("Anruf Meier", jetzt: jetzt, kalender: kal),
                                                                        art: .termin, jetzt: jetzt, kalender: kal) else {
            Issue.record("kein Termin"); return
        }
        #expect(jetztGleich.beginn == um(28, 14) && jetztGleich.ende == um(28, 15))
        guard case .aufgabe(let a) = Schnelleintrag.vorschlag(Schnelleintrag.lesen("Morgen 10 Uhr Zahnarzt", jetzt: jetzt, kalender: kal),
                                                               art: .aufgabe, jetzt: jetzt, kalender: kal) else {
            Issue.record("keine Aufgabe"); return
        }
        #expect(a.faellig == um(29, 10))
    }

    @Test("S-038 Ein Termin heute zu einer Uhrzeit, die schon vorbei ist, bleibt heute")
    func vorbei() {
        let e = Schnelleintrag.lesen("9 Uhr Nachtrag", jetzt: jetzt, kalender: kal)
        #expect(e.tag == nil && e.stunde == 9)
        guard case .termin(let t) = Schnelleintrag.vorschlag(e, art: nil, jetzt: jetzt, kalender: kal) else {
            Issue.record("kein Termin"); return
        }
        #expect(t.beginn == um(28, 9))
    }

    @Test("S-038 Ein Tastenkürzel braucht zwei von ⌘, ⌥ und ⌃ und darf kein Kürzel des Mac sein")
    func kuerzel() {
        let standard = Tastenkuerzel.standard
        #expect(standard.anzeige == "⌃⌥⌘N")
        #expect(Tastenkuerzel.pruefen(standard) == nil)
        // Nur ⌘ oder nur ⌥: das brauchen andere Programme (Kopieren, Sonderzeichen).
        #expect(Tastenkuerzel.pruefen(Tastenkuerzel(taste: "Q", tastencode: 12, befehl: true)) == .braucht)
        #expect(Tastenkuerzel.pruefen(Tastenkuerzel(taste: "N", tastencode: 45, wahl: true, umschalt: true)) == .braucht)
        #expect(Tastenkuerzel.pruefen(Tastenkuerzel(taste: "Q", tastencode: 12, steuer: true, befehl: true)) == .vergeben)
        #expect(Tastenkuerzel.pruefen(Tastenkuerzel(taste: "Leertaste", tastencode: 49, wahl: true, befehl: true)) == .vergeben)
        #expect(Tastenkuerzel(taste: "T", tastencode: 17, wahl: true, befehl: true, umschalt: true).anzeige == "⌥⇧⌘T")
    }
}
