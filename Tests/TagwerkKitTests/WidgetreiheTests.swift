import Testing
@testable import TagwerkKit

@Suite("S-012 Widgetreihe")
struct WidgetreiheTests {
    @Test("S-012 Verschieben eines Widgets ändert die Reihenfolge wie erwartet und übersteht Speichern und Laden")
    func verschiebenSpeichernLaden() {
        let start: [WidgetArt] = [.heute, .dringend, .monat]
        let nachVorn = Widgetreihe.verschieben(start, .monat, an: 0)
        #expect(nachVorn == [.monat, .heute, .dringend])
        let nachHinten = Widgetreihe.verschieben(start, .heute, an: 2)
        #expect(nachHinten == [.dringend, .monat, .heute])
        #expect(Widgetreihe.verschieben(start, .dringend, an: 9) == [.heute, .monat, .dringend])
        let ganz = Widgetreihe.verschieben(WidgetArt.allCases, .monat, an: 0)
        #expect(Widgetreihe.laden(Widgetreihe.text(ganz)) == ganz)
    }

    @Test("S-012 Gespeicherte Reihenfolge: Unbekanntes fällt weg, fehlende Widgets kommen hinten dazu")
    func ladenAlterStand() {
        // Gespeichert unter Version 1b mit drei Widgets; was später dazukam, steht dahinter.
        #expect(Widgetreihe.laden("monat,wetter-alt,heute") == [.monat, .heute, .dringend, .wetter, .system, .notizen, .morgen])
        #expect(Widgetreihe.laden(nil) == WidgetArt.allCases)
        #expect(Widgetreihe.laden("monat,monat,heute") == [.monat, .heute, .dringend, .wetter, .system, .notizen, .morgen])
    }

    @Test("S-012 Das erste Widget kann nicht nach vorne, das letzte nicht nach hinten")
    func rand() {
        let reihe: [WidgetArt] = [.heute, .dringend, .monat]
        #expect(!Widgetreihe.kann(reihe, .heute, .nachVorne))
        #expect(Widgetreihe.kann(reihe, .heute, .nachHinten))
        #expect(!Widgetreihe.kann(reihe, .monat, .nachHinten))
        #expect(Widgetreihe.kann(reihe, .monat, .nachVorne))
    }
}
