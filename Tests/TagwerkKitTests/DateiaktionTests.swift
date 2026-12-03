import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-099 Dateien ordnen: Namen und Rückgängig")
struct DateiaktionTests {
    @Test func `S-099 Namen bei Kollision wie im Finder: „Name 2“ vor der Endung`() {
        #expect(Dateimanager.freierName("Neuer Ordner", ordner: true, vorhanden: []) == "Neuer Ordner")
        #expect(Dateimanager.freierName("Neuer Ordner", ordner: true, vorhanden: ["neuer ordner", "Neuer Ordner 2"]) == "Neuer Ordner 3")
        #expect(Dateimanager.freierName("Rechnung.pdf", vorhanden: ["Rechnung.pdf"]) == "Rechnung 2.pdf")
        #expect(Dateimanager.freierName("Archiv.v2", ordner: true, vorhanden: ["Archiv.v2"]) == "Archiv.v2 2")
        #expect(Dateimanager.kopieName("Rechnung.pdf", vorhanden: ["Rechnung.pdf"]) == "Rechnung Kopie.pdf")
        #expect(Dateimanager.kopieName("Rechnung.pdf", vorhanden: ["Rechnung.pdf", "Rechnung Kopie.pdf"]) == "Rechnung Kopie 2.pdf")
        #expect(Dateimanager.teile(".profil", ordner: false).endung == nil)
    }

    @Test func `S-099 was ein Name nicht darf, und wann die Endung sich ändert`() {
        let da: Set<String> = ["Rechnung.pdf", "Fotos"]
        #expect(Dateimanager.namensfehler("  ", alt: "a", vorhanden: da) == .leer)
        #expect(Dateimanager.namensfehler("a/b", alt: "a", vorhanden: da) == .schraegstrich)
        #expect(Dateimanager.namensfehler(".geheim", alt: "a", vorhanden: da) == .punktAmAnfang)
        #expect(Dateimanager.namensfehler("fotos", alt: "a", vorhanden: da) == .vergeben("fotos"))
        #expect(Dateimanager.namensfehler("FOTOS", alt: "Fotos", vorhanden: da) == nil)
        #expect(Dateimanager.endungGeaendert(alt: "Rechnung.pdf", neu: "Rechnung.txt", ordner: false))
        #expect(Dateimanager.endungGeaendert(alt: "Rechnung.pdf", neu: "Rechnung", ordner: false))
        #expect(!Dateimanager.endungGeaendert(alt: "Rechnung.pdf", neu: "Brief.PDF", ordner: false))
        #expect(!Dateimanager.endungGeaendert(alt: "Fotos", neu: "Fotos.alt", ordner: true))
    }

    @Test func `S-099 Rückgängig-Plan je Aktion: Neues in den Papierkorb, Altes zurück an seinen Ort`() {
        let a = URL(fileURLWithPath: "/tmp/x/a"), b = URL(fileURLWithPath: "/tmp/x/b"), p = URL(fileURLWithPath: "/tmp/papierkorb/a")
        let c = URL(fileURLWithPath: "/tmp/x/c"), pc = URL(fileURLWithPath: "/tmp/papierkorb/c")
        #expect(Dateiaktion.angelegt(a).rueckgaengig == [.inDenPapierkorb(a)])
        #expect(Dateiaktion.umbenannt(von: a, nach: b).rueckgaengig == [.verschieben(von: b, nach: a)])
        #expect(Dateiaktion.dupliziert([a, b]).rueckgaengig == [.inDenPapierkorb(b), .inDenPapierkorb(a)])
        #expect(Dateiaktion.papierkorb([.init(von: a, nach: p), .init(von: c, nach: pc)]).rueckgaengig
                == [.verschieben(von: pc, nach: c), .verschieben(von: p, nach: a)])
        #expect(Dateiaktion.verschoben([.init(von: a, nach: b)]).rueckgaengig == [.verschieben(von: b, nach: a)])
        #expect(Dateiaktion.kopiert([b]).rueckgaengig == [.inDenPapierkorb(b)])
    }
}

@Suite("S-100 Kopieren und Bewegen")
struct UebertragungTests {
    let ziel = URL(fileURLWithPath: "/tmp/ziel", isDirectory: true)
    let a = URL(fileURLWithPath: "/tmp/quelle/Rechnung.pdf")
    let b = URL(fileURLWithPath: "/tmp/quelle/Fotos", isDirectory: true)

    @Test func `S-100 Entscheidung: gleiches Laufwerk bewegt, anderes kopiert, ⌥ kopiert immer`() {
        #expect(Dateimanager.artBeimZiehen(gleichesLaufwerk: true, wahltaste: false) == .bewegen)
        #expect(Dateimanager.artBeimZiehen(gleichesLaufwerk: false, wahltaste: false) == .kopieren)
        #expect(Dateimanager.artBeimZiehen(gleichesLaufwerk: true, wahltaste: true) == .kopieren)
        #expect(Dateimanager.inSichSelbst(b, ziel: b.appending(path: "Urlaub")))
        #expect(Dateimanager.inSichSelbst(b, ziel: b))
        #expect(!Dateimanager.inSichSelbst(b, ziel: URL(fileURLWithPath: "/tmp/quelle/Fotos alt")))
    }

    @Test func `S-100 Kollisionen: fragen, dann ersetzen, beide behalten oder stoppen`() throws {
        let da: Set<String> = ["rechnung.pdf", "Brief.txt"]
        #expect(Dateimanager.kollisionen([a, b], nach: ziel, art: .kopieren, vorhanden: da) == ["Rechnung.pdf"])
        #expect(Dateimanager.plan([a, b], nach: ziel, art: .kopieren, vorhanden: da) == nil)
        #expect(Dateimanager.plan([a, b], nach: ziel, art: .kopieren, vorhanden: da, antwort: .stoppen) == nil)
        let ersetzen = try #require(Dateimanager.plan([a, b], nach: ziel, art: .bewegen, vorhanden: da, antwort: .ersetzen))
        #expect(ersetzen.map(\.ziel.lastPathComponent) == ["Rechnung.pdf", "Fotos"])
        #expect(ersetzen.first?.ersetzt?.lastPathComponent == "rechnung.pdf" && ersetzen.last?.ersetzt == nil)
        let beide = try #require(Dateimanager.plan([a, b], nach: ziel, art: .kopieren, vorhanden: da, antwort: .beideBehalten))
        #expect(beide.map(\.ziel.lastPathComponent) == ["Rechnung 2.pdf", "Fotos"] && beide.allSatisfy { $0.ersetzt == nil })
    }

    @Test func `S-100 im eigenen Ordner: kopieren macht „Kopie“, bewegen tut nichts; gleiche Namen aus zwei Ordnern`() throws {
        let quelle = URL(fileURLWithPath: "/tmp/quelle", isDirectory: true)
        let kopie = try #require(Dateimanager.plan([a], nach: quelle, art: .kopieren, vorhanden: ["Rechnung.pdf"]))
        #expect(kopie.map(\.ziel.lastPathComponent) == ["Rechnung Kopie.pdf"])
        #expect(Dateimanager.plan([a], nach: quelle, art: .bewegen, vorhanden: ["Rechnung.pdf"])?.isEmpty == true)
        let zwei = try #require(Dateimanager.plan([a, URL(fileURLWithPath: "/tmp/anders/Rechnung.pdf")], nach: ziel, art: .kopieren, vorhanden: []))
        #expect(zwei.map(\.ziel.lastPathComponent) == ["Rechnung.pdf", "Rechnung 2.pdf"])
    }

    @Test func `S-100 Rückgängig: Kopien in den Papierkorb, Bewegtes zurück, Ersetztes aus dem Papierkorb`() {
        let p = URL(fileURLWithPath: "/tmp/papierkorb/Rechnung.pdf"), neu = ziel.appending(path: "Rechnung.pdf")
        #expect(Dateiaktion.kopiert([neu]).rueckgaengig == [.inDenPapierkorb(neu)])
        #expect(Dateiaktion.verschoben([.init(von: a, nach: neu)]).rueckgaengig == [.verschieben(von: neu, nach: a)])
        #expect(Dateiaktion.papierkorb([.init(von: neu, nach: p)]).rueckgaengig == [.verschieben(von: p, nach: neu)])
    }

    @Test func `S-100 über eine Verknüpfung geöffnet: derselbe Ordner, kein Ordner in sich selbst, nie die eigene Quelle ersetzen`() throws {
        let fm = FileManager.default
        let basis = fm.temporaryDirectory.appending(path: "Uebertragung-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: basis) }
        let a = basis.appending(path: "A")
        try fm.createDirectory(at: a.appending(path: "x"), withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: basis.appending(path: "Zu A"), withDestinationURL: a)
        let ueberLink = basis.appending(path: "Zu A")
        #expect(Dateimanager.imSelbenOrdner(a.appending(path: "x"), ueberLink))
        #expect(Dateimanager.inSichSelbst(a, ziel: ueberLink.appending(path: "x")))
        #expect(!Dateimanager.inSichSelbst(a.appending(path: "x"), ziel: a))
        // Ersetzen von „x“ in A, während A/x/x kopiert wird: das würde die Quelle wegwerfen.
        let tief = a.appending(path: "x/x")
        try fm.createDirectory(at: tief, withIntermediateDirectories: true)
        let plan = try #require(Dateimanager.plan([tief], nach: a, art: .bewegen, vorhanden: ["x"], antwort: .ersetzen))
        #expect(plan.first?.ersetzt != nil)
        #expect(Dateimanager.ersetztEigeneQuelle(plan) == plan.first?.ersetzt)
        let harmlos = try #require(Dateimanager.plan([basis.appending(path: "y")], nach: a, art: .kopieren, vorhanden: ["y"], antwort: .ersetzen))
        #expect(Dateimanager.ersetztEigeneQuelle(harmlos) == nil)
    }
}
