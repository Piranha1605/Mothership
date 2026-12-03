import Foundation
import Testing
@testable import TagwerkKit

@Suite("Feintuning 20 Testcenter")
struct TestcenterTests {
    func aufgabe(_ id: String) -> Pruefaufgabe { Pruefaufgabe.alle.first { $0.id == id }! }

    @Test("Sechs Aufgaben, je Fähigkeit eine")
    func aufgaben() {
        #expect(Pruefaufgabe.alle.map(\.faehigkeit) == Faehigkeit.allCases)
    }

    @Test("Die Bewertung: richtige Antworten bestehen, auch mit Drumherum; falsche nicht")
    func bewertung() {
        #expect(aufgabe("rechnen").bestanden("391"))
        #expect(aufgabe("rechnen").bestanden("Das Ergebnis ist 391."))
        #expect(!aufgabe("rechnen").bestanden("381"))
        #expect(aufgabe("anweisungen").bestanden("Blau."))
        #expect(!aufgabe("anweisungen").bestanden("Der Himmel ist blau."))
        #expect(aufgabe("zusammenfassen").bestanden("Kunde Meier möchte das Angebot für das Lager bis Freitag, unter 40 000 Euro."))
        #expect(!aufgabe("zusammenfassen").bestanden("Es gab Kuchen."))
        #expect(aufgabe("strukturiert").bestanden("```json\n{\"titel\": \"Zahnarzt\", \"monat\": 3, \"tag\": 12, \"uhrzeit\": \"09:30\"}\n```"))
        #expect(aufgabe("strukturiert").bestanden("{\"titel\": \"Zahnarzt\", \"monat\": \"3\", \"tag\": \"12\", \"uhrzeit\": \"9:30\"}"))
        #expect(!aufgabe("strukturiert").bestanden("Am 12. März um 9:30 Uhr ist Zahnarzt."))
        #expect(aufgabe("werkzeuge").bestanden("{\"werkzeug\": \"wetter\", \"argumente\": {\"ort\": \"Hamburg\"}}"))
        #expect(!aufgabe("werkzeuge").bestanden("{\"werkzeug\": \"kalender\", \"argumente\": {\"datum\": \"morgen\"}}"))
        #expect(aufgabe("uebersetzen").bestanden("The dog is sleeping in the garden."))
        #expect(!aufgabe("uebersetzen").bestanden("Le chien dort dans le jardin."))
    }

    @Test("Das Urteil nennt, wofür ein Modell gut ist")
    func urteil() {
        var e = Testergebnis(modellID: "a", name: "A", datum: .now)
        e.einzeln["rechnen"] = Einzelergebnis(bestanden: true, sekunden: 1, antwort: "391")
        e.einzeln["uebersetzen"] = Einzelergebnis(bestanden: true, sekunden: 3, antwort: "dog")
        e.einzeln["werkzeuge"] = Einzelergebnis(bestanden: false, sekunden: 0, antwort: "", fehler: "zu lange")
        #expect(e.staerken == [.rechnen, .uebersetzen])
        #expect(e.schwaechen == [.werkzeuge])
        #expect(e.bestanden == 2)
        #expect(e.mittlereSekunden == 2)
        #expect(e.urteil.contains("Rechnen") && e.urteil.contains("Übersetzen"))
    }
}
