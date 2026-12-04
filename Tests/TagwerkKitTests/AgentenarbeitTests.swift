import Foundation
import Testing
@testable import TagwerkKit

/// Fehler 1.5: Ein Morgenüberblick mit der Erlaubnis „Dateien“ ordnete Dateien statt den Tag zusammenzufassen.
struct AgentenarbeitTests {
    @Test func `Morgenüberblick fasst zusammen, auch wenn Dateien oder E-Mails angehakt sind`() {
        var a = Morgenueberblick.agent
        a.rechte = [.termine, .aufgaben, .dateien, .mails]
        #expect(Agentenpruefung.arbeit(a) == .morgenueberblick)
    }

    @Test func `eigener Agent mit Dateien ordnet, mit E-Mails liest er Mails, sonst antwortet er`() {
        #expect(Agentenpruefung.arbeit(Agent(name: "A", auftrag: "x", rechte: [.dateien])) == .dateienOrdnen)
        #expect(Agentenpruefung.arbeit(Agent(name: "A", auftrag: "x", rechte: [.mails])) == .mailsDurchsehen)
        #expect(Agentenpruefung.arbeit(Agent(name: "A", auftrag: "x", rechte: [.termine])) == .antworten)
    }

    @Test func `Morgenüberblick bietet nur Lese-Erlaubnisse an`() {
        let angeboten = Agentenpruefung.angeboten(Morgenueberblick.agent)
        #expect(!angeboten.contains(.dateien) && !angeboten.contains(.mails))
        #expect(angeboten.contains(.termine) && angeboten.contains(.aufgaben))
        #expect(Agentenpruefung.angeboten(Agent(name: "A", auftrag: "x")) == Agentenrecht.allCases)
    }

    @Test func `bereinigt nimmt dem Morgenüberblick Dateien, Ordner und E-Mails`() {
        var a = Morgenueberblick.agent
        a.rechte = [.termine, .dateien, .mails]
        a.ordner = [Data([1, 2])]
        let b = Agentenpruefung.bereinigt(a)
        #expect(b.rechte == [.termine] && b.ordner.isEmpty)
        let eigen = Agent(name: "A", auftrag: "x", rechte: [.dateien])
        #expect(Agentenpruefung.bereinigt(eigen) == eigen)
    }

    @Test func `Agent mit Quellen beobachtet sie, vor Dateien und E-Mails`() {
        #expect(Agentenpruefung.arbeit(Agent(name: "A", auftrag: "x", rechte: [.quellen, .internet])) == .quellenBeobachten)
        #expect(Agentenpruefung.arbeit(Agent(name: "A", auftrag: "x", rechte: [.quellen, .dateien, .mails])) == .quellenBeobachten)
    }

    @Test func `Morgenüberblick bietet Quellen nicht an und bereinigt sie`() {
        #expect(!Agentenpruefung.angeboten(Morgenueberblick.agent).contains(.quellen))
        var a = Morgenueberblick.agent
        a.rechte = [.termine, .quellen]
        #expect(Agentenpruefung.bereinigt(a).rechte == [.termine])
        #expect(Agentenpruefung.arbeit(a) == .morgenueberblick)
    }
}
