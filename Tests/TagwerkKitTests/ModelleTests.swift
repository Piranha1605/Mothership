import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-028 Modelle")
struct ModelleTests {
    let ollama = Modelleintrag(id: "programm:llama3.2", name: "llama3.2", herkunft: .programm, groesseGB: 2.0)
    let gross = Modelleintrag(id: "programm:llama3.1:70b", name: "llama3.1:70b", herkunft: .programm, groesseGB: 40.0)

    @Test("S-028 Jede Aufgabe hat höchstens ein Modell; ein entferntes Modell lässt seine Aufgabe ohne Modell")
    func zuordnung() throws {
        var v = Modellverwaltung()
        // Von Anfang an: Chat und Recherche bei der Apple-KI, Sprache bei Apples Spracherkennung.
        #expect(v.modell(fuer: .chat)?.id == Modelleintrag.appleKI.id)
        #expect(v.modell(fuer: .sprache)?.id == Modelleintrag.appleSprache.id)
        v.hinzufuegen([ollama, gross])
        try v.zuordnen(.chat, ollama.id, grenzeGB: 8)
        #expect(v.modell(fuer: .chat)?.id == ollama.id)
        // Höchstens eins je Aufgabe: das neue ersetzt das alte, die Apple-KI behält nur ihre anderen Aufgaben.
        #expect(v.aufgaben(von: Modelleintrag.appleKI.id) == [.recherche])
        try v.zuordnen(.recherche, ollama.id, grenzeGB: 8)
        #expect(v.aufgaben(von: ollama.id) == [.chat, .recherche])
        v.entfernen(ollama.id)
        #expect(v.modell(fuer: .chat) == nil && v.modell(fuer: .recherche) == nil)
        #expect(!v.modelle.contains { $0.id == ollama.id })
        // Die Modelle von Apple lassen sich nicht entfernen.
        v.entfernen(Modelleintrag.appleKI.id)
        #expect(v.modelle.contains { $0.id == Modelleintrag.appleKI.id })
        // „Keins“ geht auch.
        v.leeren(.sprache)
        #expect(v.modell(fuer: .sprache) == nil)
    }

    @Test("S-028 Ein Modell bekommt nur Aufgaben, die es kann, und nur innerhalb der Speichergrenze")
    func grenzen() {
        var v = Modellverwaltung()
        v.hinzufuegen([ollama, gross])
        #expect(throws: ModellFehler.kannNicht) { try v.zuordnen(.sprache, ollama.id, grenzeGB: 8) }
        #expect(throws: ModellFehler.zuGross(braucht: 48, grenze: 8)) { try v.zuordnen(.chat, gross.id, grenzeGB: 8) }
        #expect(v.modell(fuer: .chat)?.id == Modelleintrag.appleKI.id)
        // Der Speicherbedarf ist etwas mehr als die Größe der Datei.
        #expect(ollama.speicherGB == 3 && gross.speicherGB == 48)
    }

    @Test("S-028 Ein eigenes KI-Programm geht nur auf diesem Mac")
    func adresse() {
        #expect(Programmadresse.pruefen("localhost:11434")?.absoluteString == "http://localhost:11434")
        #expect(Programmadresse.pruefen("http://127.0.0.1:1234/")?.absoluteString == "http://127.0.0.1:1234")
        #expect(Programmadresse.pruefen("http://[::1]:11434")?.absoluteString == "http://[::1]:11434")
        #expect(Programmadresse.pruefen("https://api.example.com") == nil)
        #expect(Programmadresse.pruefen("http://192.168.1.5:11434") == nil)
        #expect(Programmadresse.pruefen("ftp://localhost:21") == nil)
        #expect(Programmadresse.pruefen("") == nil)
    }

    @Test("S-028 „Verbindung prüfen“ liest die Modelle von Ollama und von LM Studio")
    func antworten() throws {
        let ollamaJSON = #"{"models":[{"name":"llama3.2:latest","size":2019393189},{"name":"qwen2.5:7b","size":4683087332}]}"#
        let lm = #"{"object":"list","data":[{"id":"qwen2.5-7b-instruct","object":"model"}]}"#
        let (artA, a) = try Programmantwort.modelle(aus: Data(ollamaJSON.utf8))
        #expect(artA == .ollama && a.map(\.name) == ["llama3.2:latest", "qwen2.5:7b"] && a.first?.groesseGB == 2.0 && a.first?.id == "programm:llama3.2:latest")
        let (artB, b) = try Programmantwort.modelle(aus: Data(lm.utf8))
        #expect(artB == .openAI && b.map(\.name) == ["qwen2.5-7b-instruct"] && b.first?.groesseGB == nil)
        #expect(throws: (any Error).self) { try Programmantwort.modelle(aus: Data("<html>".utf8)) }
    }

    @Test("S-028 Die Antwort eines KI-Programms kommt Stück für Stück, wie bei Ollama und LM Studio")
    func stuecke() {
        #expect(Programmantwort.stueck(#"{"message":{"role":"assistant","content":"Hal"},"done":false}"#, art: .ollama) == "Hal")
        #expect(Programmantwort.stueck(#"{"message":{"content":""},"done":true}"#, art: .ollama) == "")
        #expect(Programmantwort.stueck(#"data: {"choices":[{"delta":{"content":"lo"}}]}"#, art: .openAI) == "lo")
        #expect(Programmantwort.stueck("data: [DONE]", art: .openAI) == nil)
        #expect(Programmantwort.stueck("", art: .openAI) == nil)
        // Die ganze Antwort ohne Stücke (für Erkennen, Notiz und Diagramm).
        #expect(Programmantwort.ganz(Data(#"{"message":{"content":"flowchart TD"}}"#.utf8), art: .ollama) == "flowchart TD")
        #expect(Programmantwort.ganz(Data(#"{"choices":[{"message":{"content":"ok"}}]}"#.utf8), art: .openAI) == "ok")
    }

    @Test("S-028 Was ein KI-Programm als JSON liest, wird zur Erkennung wie bei der Apple-KI")
    func json() {
        let e = Programmantwort.erkennungen(#"Klar! {"art":"termin","titel":"Zahnarzt","datum":"2026-11-28","uhrzeit":"10:00"}"#)
        #expect(e == [Erkennung(art: "termin", titel: "Zahnarzt", datum: "2026-11-28", uhrzeit: "10:00")])
        let liste = Programmantwort.erkennungen(#"[{"titel":"Angebot schicken","dringlichkeit":"hoch"},{"titel":"Preise klären"}]"#, art: "aufgabe")
        #expect(liste.map(\.titel) == ["Angebot schicken", "Preise klären"] && liste.first?.dringlichkeit == "hoch" && liste.first?.art == "aufgabe")
        #expect(Programmantwort.erkennungen("kein JSON").isEmpty)
    }

    @Test("S-028 Eine kleinere Speichergrenze nimmt zu großen Modellen ihre Aufgaben; verschwundene Modelle gehen")
    func grenzeUndAbgleich() throws {
        var v = Modellverwaltung()
        let mittel = Modelleintrag(id: "programm:m", name: "m", herkunft: .programm, groesseGB: 6)
        v.hinzufuegen([ollama, mittel])
        try v.zuordnen(.chat, mittel.id, grenzeGB: 8)
        try v.zuordnen(.recherche, ollama.id, grenzeGB: 8)
        #expect(v.grenzeAnwenden(4) == [.chat])
        #expect(v.modell(fuer: .chat) == nil && v.modell(fuer: .recherche)?.id == ollama.id)
        v.programmModelle([mittel])
        #expect(v.modell(fuer: .recherche) == nil && v.modelle.map(\.id) == [Modelleintrag.appleKI.id, Modelleintrag.appleSprache.id, mittel.id])
    }

    @Test("S-028 Ohne Modell für den Chat sagt Mothership das; ein Modell aus dem eigenen Programm ist bereit ohne Apple-KI")
    func zustand() {
        let an = KIEinstellungen()
        #expect(KIPruefung.zustand(an, apple: .verfuegbar, chat: nil) == .nichtVerfuegbar(.keinModell))
        #expect(KIPruefung.satz(.nichtVerfuegbar(.keinModell)).contains("kein Modell"))
        #expect(KIPruefung.zustand(an, apple: .appleIntelligenceAus, chat: ollama) == .bereit)
        #expect(KIPruefung.zustand(an, apple: .appleIntelligenceAus, chat: .appleKI) == .nichtVerfuegbar(.appleIntelligenceAus))
    }

    @Test("S-028 Gespeicherte Modelle laden weiter, auch wenn Felder fehlen; Apples Modelle sind immer da")
    func laden() throws {
        let alt = #"{"modelle":[{"name":"kaputt"},{"id":"programm:x","name":"x","herkunft":"programm"}]}"#
        let v = try JSONDecoder().decode(Modellverwaltung.self, from: Data(alt.utf8))
        #expect(v.modelle.map(\.id) == [Modelleintrag.appleKI.id, Modelleintrag.appleSprache.id, "programm:x"])
        #expect(v.modell(fuer: .chat)?.id == Modelleintrag.appleKI.id && v.adresse == "")
    }
}
