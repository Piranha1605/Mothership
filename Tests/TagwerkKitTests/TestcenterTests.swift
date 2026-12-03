import Foundation
import Testing
@testable import TagwerkKit

@Suite("Feintuning 20 Testcenter")
struct TestcenterTests {
    func aufgabe(_ id: String) -> Pruefaufgabe { Pruefaufgabe.alle.first { $0.id == id }! }

    @Test("Acht Aufgaben, je Fähigkeit eine")
    func aufgaben() {
        #expect(Pruefaufgabe.alle.map(\.faehigkeit) == Faehigkeit.allCases)
        #expect(Pruefaufgabe.alle.count == 8)
    }

    @Test("Feintuning 22: Programmieren darf fünf Minuten dauern, die anderen 90 Sekunden")
    func zeiten() {
        #expect(aufgabe("webseite").hoechstens == 300 && aufgabe("spiel").hoechstens == 300)
        #expect(aufgabe("webseite").istProgramm && aufgabe("spiel").istProgramm && !aufgabe("rechnen").istProgramm)
        #expect(aufgabe("rechnen").hoechstens == 90)
        #expect(Pruefaufgabe.bilder.allSatisfy { aufgabe("webseite").frage.contains("bilder/\($0.datei)") })
        #expect(aufgabe("spiel").frage.contains("Pfeiltasten"))
    }

    static let seite = """
    Hier ist die Seite:
    ```html
    <!DOCTYPE html><html><head><style>@keyframes schweben { from { opacity: 0 } to { opacity: 1 } }</style></head>
    <body><h1>Mothership</h1><img src="bilder/startseite.jpg" alt="Start"><img src='bilder/wiki.jpg'>
    <svg viewBox="0 0 10 10"><circle r="4"/></svg></body></html>
    ```
    Viel Spaß!
    """

    static let spiel = """
    <html><body><canvas id="feld"></canvas><script>
    document.addEventListener('keydown', e => { if (e.key === 'ArrowUp') {} if (e.key === 'ArrowDown') {}
    if (e.key === 'ArrowLeft') {} if (e.key === 'ArrowRight') {} });
    function runde() { requestAnimationFrame(runde) } runde();
    </script></body></html>
    """

    @Test("Feintuning 22: das HTML aus der Antwort, auch im Codeblock mit Text drumherum")
    func htmlAusAntwort() {
        #expect(Testcenter.html(Self.seite)?.hasPrefix("<!DOCTYPE html>") == true)
        #expect(Testcenter.html(Self.seite)?.hasSuffix("</html>") == true)
        #expect(Testcenter.html("Text davor <html><body>x</body></html> und danach") == "<html><body>x</body></html>")
        #expect(Testcenter.html("Kein HTML, nur Text.") == nil)
    }

    @Test("Feintuning 22: die Webseite braucht Mothership, zwei echte Bilder, eigene Grafik und Animation, nichts aus dem Internet")
    func webseite() {
        let w = aufgabe("webseite")
        #expect(w.bestanden(Self.seite))
        #expect(!w.bestanden(Self.seite.replacingOccurrences(of: "<h1>Mothership</h1>", with: "<h1>Meine App</h1>")))
        #expect(!w.bestanden(Self.seite.replacingOccurrences(of: "@keyframes", with: "")))
        #expect(!w.bestanden(Self.seite.replacingOccurrences(of: "<svg viewBox=\"0 0 10 10\"><circle r=\"4\"/></svg>", with: "")))
        #expect(!w.bestanden(Self.seite.replacingOccurrences(of: "<img src='bilder/wiki.jpg'>", with: "")))
        #expect(!w.bestanden(Self.seite.replacingOccurrences(of: "</style>", with: "</style><script src=\"https://cdn.example.com/x.js\"></script>")))
        #expect(!w.bestanden("Mothership ist eine App mit Bildern und Animationen."))
    }

    @Test("Feintuning 22: das Spiel braucht Zeichenfläche, alle vier Pfeiltasten und eine Spielschleife")
    func spiel() {
        let s = aufgabe("spiel")
        #expect(s.bestanden(Self.spiel))
        #expect(s.bestanden(Self.spiel.replacingOccurrences(of: "e.key === 'ArrowUp'", with: "e.keyCode === 38")
            .replacingOccurrences(of: "e.key === 'ArrowDown'", with: "e.keyCode === 40")
            .replacingOccurrences(of: "e.key === 'ArrowLeft'", with: "e.keyCode === 37")
            .replacingOccurrences(of: "e.key === 'ArrowRight'", with: "e.keyCode === 39")))
        #expect(!s.bestanden(Self.spiel.replacingOccurrences(of: "ArrowLeft", with: "a")))
        #expect(!s.bestanden(Self.spiel.replacingOccurrences(of: "requestAnimationFrame(runde)", with: "")))
        #expect(!s.bestanden(Self.spiel.replacingOccurrences(of: "<canvas id=\"feld\"></canvas>", with: "")))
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
