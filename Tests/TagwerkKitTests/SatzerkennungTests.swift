import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-025 Satzerkennung")
struct SatzerkennungTests {
    let kal = Monatsraster.kalender(TimeZone(identifier: "Europe/Berlin")!)
    var jetzt: Date { kal.date(from: DateComponents(year: 2026, month: 11, day: 27, hour: 8))! }

    func um(_ t: Int, _ h: Int, _ m: Int = 0, monat: Int = 11) -> Date {
        kal.date(from: DateComponents(year: 2026, month: monat, day: t, hour: h, minute: m))!
    }

    @Test("S-025 Die Antwort der KI wird in einen Termin- oder Aufgaben-Vorschlag übersetzt, den die Person bestätigt")
    func vorschlaege() {
        // „Morgen 10 Uhr Zahnarzt“: ein Termin von 10 bis 11 Uhr.
        guard case .termin(let zahnarzt)? = Satzerkennung.vorschlag(
            aus: Erkennung(art: "termin", titel: "Zahnarzt", datum: "2026-11-28", uhrzeit: "10:00"), jetzt: jetzt, kalender: kal)
        else { Issue.record("kein Termin"); return }
        #expect(zahnarzt.titel == "Zahnarzt" && zahnarzt.beginn == um(28, 10) && zahnarzt.ende == um(28, 11) && !zahnarzt.ganztaegig)
        // Mit Dauer und ohne Uhrzeit.
        if case .termin(let lang)? = Satzerkennung.vorschlag(aus: Erkennung(art: "termin", titel: "Workshop", datum: "2026-12-02",
                                                                            uhrzeit: "13:30", dauerMinuten: 90), jetzt: jetzt, kalender: kal) {
            #expect(lang.beginn == um(2, 13, 30, monat: 12) && lang.ende == um(2, 15, 0, monat: 12))
        } else { Issue.record("kein Termin mit Dauer") }
        if case .termin(let ganz)? = Satzerkennung.vorschlag(aus: Erkennung(art: "termin", titel: "Messe", datum: "2026-11-30"),
                                                             jetzt: jetzt, kalender: kal) {
            #expect(ganz.ganztaegig && ganz.beginn == um(30, 0) && ganz.ende == um(1, 0, monat: 12))
        } else { Issue.record("kein ganztägiger Termin") }
        // „Angebot bis Freitag, dringend“: eine Aufgabe, fällig Freitag, hoch dringlich.
        guard case .aufgabe(let angebot)? = Satzerkennung.vorschlag(
            aus: Erkennung(art: "aufgabe", titel: "Angebot schicken", datum: "2026-12-04", dringlichkeit: "hoch"), jetzt: jetzt, kalender: kal)
        else { Issue.record("keine Aufgabe"); return }
        #expect(angebot.titel == "Angebot schicken" && angebot.faellig == um(4, 0, monat: 12) && angebot.dringlichkeit == .hoch)
        // Keine Bitte zum Anlegen, leerer Titel, kaputte Daten: kein Vorschlag.
        #expect(Satzerkennung.vorschlag(aus: Erkennung(art: "keins", titel: "Hallo"), jetzt: jetzt, kalender: kal) == nil)
        #expect(Satzerkennung.vorschlag(aus: Erkennung(art: "termin", titel: "  ", datum: "2026-11-28"), jetzt: jetzt, kalender: kal) == nil)
        #expect(Satzerkennung.vorschlag(aus: Erkennung(art: "termin", titel: "X", datum: "morgen"), jetzt: jetzt, kalender: kal) == nil)
        #expect(Satzerkennung.vorschlag(aus: Erkennung(art: "termin", titel: "X", datum: "2026-11-28", uhrzeit: "25:99"),
                                        jetzt: jetzt, kalender: kal) == nil)
        // Eine Aufgabe ohne Datum ist erlaubt; eine unbekannte Dringlichkeit wird „keine“.
        if case .aufgabe(let ohne)? = Satzerkennung.vorschlag(aus: Erkennung(art: "aufgabe", titel: "Ideen sammeln", dringlichkeit: "super"),
                                                              jetzt: jetzt, kalender: kal) {
            #expect(ohne.faellig == nil && ohne.dringlichkeit == .keine)
        } else { Issue.record("keine Aufgabe ohne Datum") }
    }

    @Test("S-025 Die KI bekommt das heutige Datum und die nächsten Tage mit Wochentag, um „Freitag“ zu verstehen")
    func rahmen() {
        let text = Erkennungsrahmen.anweisungen(jetzt: jetzt, kalender: kal)
        #expect(text.contains("Heute ist Freitag 2026-11-27."))
        #expect(text.contains("Samstag 2026-11-28") && text.contains("Freitag 2026-12-04"))
        // Mit der Uhrzeit versteht die KI auch „heute Abend“ oder „in zwei Stunden“.
        #expect(text.contains("Es ist 08:00 Uhr."))
    }

    @Test("S-025 Vergangene Tage werden kein Vorschlag, eine Uhrzeit mit Sekunden schon")
    func grenzen() {
        #expect(Satzerkennung.vorschlag(aus: Erkennung(art: "termin", titel: "Zahnarzt", datum: "2026-11-26", uhrzeit: "10:00"),
                                        jetzt: jetzt, kalender: kal) == nil)
        #expect(Satzerkennung.vorschlag(aus: Erkennung(art: "aufgabe", titel: "Angebot", datum: "2026-11-20"),
                                        jetzt: jetzt, kalender: kal) == nil)
        // Heute ist erlaubt.
        #expect(Satzerkennung.vorschlag(aus: Erkennung(art: "termin", titel: "Anruf", datum: "2026-11-27", uhrzeit: "16:00"),
                                        jetzt: jetzt, kalender: kal) != nil)
        if case .termin(let t)? = Satzerkennung.vorschlag(aus: Erkennung(art: "termin", titel: "Zahnarzt", datum: "2026-11-28",
                                                                         uhrzeit: "10:00:00"), jetzt: jetzt, kalender: kal) {
            #expect(t.beginn == um(28, 10))
        } else { Issue.record("„10:00:00“ nicht gelesen") }
    }

    @Test("S-025 Nur Sätze, die ein Eintrag sein können, gehen erst durch die Erkennung")
    func vorpruefung() {
        #expect(Satzerkennung.koennteEintragSein("Morgen 10 Uhr Zahnarzt"))
        #expect(Satzerkennung.koennteEintragSein("Angebot bis Freitag, dringend"))
        #expect(Satzerkennung.koennteEintragSein("Erinnere mich an das Angebot"))
        #expect(!Satzerkennung.koennteEintragSein("Was steht heute an?"))
        #expect(!Satzerkennung.koennteEintragSein("wann habe ich morgen Zeit"))
        #expect(!Satzerkennung.koennteEintragSein("Welche Aufgaben sind dringend"))
        #expect(!Satzerkennung.koennteEintragSein("Danke!"))
        #expect(!Satzerkennung.koennteEintragSein("  "))
    }

    @Test("S-025 Die Karte zeigt und VoiceOver liest den Vorschlag in Worten")
    func worte() {
        let termin = EintragVorschlag.termin(Termin(titel: "Zahnarzt", beginn: um(28, 10), ende: um(28, 11)))
        let t = termin.text(ort: "Privat", kalender: kal)
        #expect(t.art == "Termin" && t.titel == "Zahnarzt" && t.wann == "Samstag, 28. November, 10:00–11:00 Uhr" && t.ort == "Privat")
        #expect(t.vorlesen == "Vorschlag: Termin Zahnarzt, Samstag 28. November, 10 bis 11 Uhr")
        #expect(termin.frage == "Soll ich diesen Termin anlegen?")
        let halb = EintragVorschlag.termin(Termin(titel: "Anruf", beginn: um(28, 10, 30), ende: um(28, 11, 15)))
        #expect(halb.text(ort: "", kalender: kal).vorlesen == "Vorschlag: Termin Anruf, Samstag 28. November, 10:30 bis 11:15 Uhr")
        let ganz = EintragVorschlag.termin(Termin(titel: "Messe", beginn: um(30, 0), ende: um(1, 0, monat: 12), ganztaegig: true))
        #expect(ganz.text(ort: "", kalender: kal).wann == "Montag, 30. November, ganztägig")
        let aufgabe = EintragVorschlag.aufgabe(Aufgabe(titel: "Angebot schicken", faellig: um(4, 0, monat: 12), dringlichkeit: .hoch))
        let a = aufgabe.text(ort: "Arbeit", kalender: kal)
        #expect(a.art == "Aufgabe" && a.wann == "fällig Freitag, 4. Dezember, Dringlichkeit hoch")
        #expect(a.vorlesen == "Vorschlag: Aufgabe Angebot schicken, fällig Freitag 4. Dezember, Dringlichkeit hoch")
        #expect(aufgabe.frage == "Soll ich diese Aufgabe anlegen?")
        #expect(EintragVorschlag.aufgabe(Aufgabe(titel: "Ideen")).text(ort: "", kalender: kal).wann == "ohne Datum")
    }
}
