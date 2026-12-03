import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-035 KI-Anteil")
struct KIAnteilTests {
    @Test("S-035 Die Systemanzeige zeigt, wie viel Arbeitsspeicher die KI gerade braucht, in Worten")
    func zeile() throws {
        // Ollama sagt mit /api/ps, welche Modelle geladen sind und wie viel Speicher sie belegen.
        let ps = #"{"models":[{"name":"llama3.2:latest","size":3200000000,"size_vram":3200000000},{"name":"qwen2.5:7b","size":5800000000}]}"#
        let anteil = try KIAnteil.programm(aus: Data(ps.utf8))
        #expect(anteil == .programm(bytes: 9_000_000_000, modelle: ["llama3.2:latest", "qwen2.5:7b"]))
        let z = KIAnteil.zeile(anteil, speicherGesamt: 36_000_000_000)
        // In GB wie der Ring des Arbeitsspeichers darüber (1024er); „:latest“ ist ein Detail des Programms und fällt weg.
        #expect(z.wert == Systemanzeige.groesse(9_000_000_000, .binaer) && z.anteil == 0.25 && z.detail == "llama3.2, qwen2.5:7b")
        #expect(z.vorlesen == "KI: \(Systemanzeige.groesse(9_000_000_000, .binaer)) Arbeitsspeicher, ein Viertel, für llama3.2, qwen2.5:7b")
        // Nichts geladen.
        #expect(KIAnteil.zeile(try KIAnteil.programm(aus: Data(#"{"models":[]}"#.utf8)), speicherGesamt: 36_000_000_000).wert == "kein Modell geladen")
        // Apple-KI: macOS teilt den Speicher selbst ein; ausgeschaltet; kein Modell; ohne Angabe.
        #expect(KIAnteil.zeile(.apple, speicherGesamt: 1).wert == "teilt macOS selbst ein" && KIAnteil.zeile(.apple, speicherGesamt: 1).anteil == nil)
        #expect(KIAnteil.zeile(.aus, speicherGesamt: 1).wert == "aus")
        #expect(KIAnteil.zeile(.keinModell, speicherGesamt: 1).wert == "kein Modell gewählt")
        #expect(KIAnteil.zeile(.unbekannt, speicherGesamt: 1).wert == "keine Angabe")
        #expect(throws: (any Error).self) { try KIAnteil.programm(aus: Data("<html>".utf8)) }
    }
}
