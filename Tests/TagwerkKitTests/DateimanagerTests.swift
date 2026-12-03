import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-095 Dateien: Sortierung und Versteckte")
struct DateimanagerTests {
    static func e(_ name: String, ordner: Bool = false, groesse: Int64? = 1, tag: Double = 0, art: String = "Text") -> Dateimanager.Eintrag {
        Dateimanager.Eintrag(url: URL(fileURLWithPath: "/tmp/x/\(name)"), name: name, istOrdner: ordner,
                             groesse: ordner ? nil : groesse, geaendert: Date(timeIntervalSince1970: tag * 86_400), art: ordner ? "Ordner" : art)
    }

    @Test func `S-095 Namen wie im Finder: Zahlen als Zahlen, Umlaute beim Grundbuchstaben, groß und klein gleich`() {
        let liste = ["Zebra", "Datei 10", "äpfel", "Birne", "Datei 2", "Apfel"].map { Self.e($0) }
        #expect(Dateimanager.sortiert(liste, nach: .name).map(\.name) == ["Apfel", "äpfel", "Birne", "Datei 2", "Datei 10", "Zebra"])
        #expect(Dateimanager.sortiert(liste, nach: .name, aufsteigend: false).map(\.name).first == "Zebra")
    }

    @Test func `S-095 Ordner zuerst ist wählbar und gilt auch absteigend`() {
        let liste = [Self.e("b.txt"), Self.e("Archiv", ordner: true), Self.e("a.txt"), Self.e("Zettel", ordner: true)]
        #expect(Dateimanager.sortiert(liste, nach: .name).map(\.name) == ["a.txt", "Archiv", "b.txt", "Zettel"])
        #expect(Dateimanager.sortiert(liste, nach: .name, ordnerZuerst: true).map(\.name) == ["Archiv", "Zettel", "a.txt", "b.txt"])
        #expect(Dateimanager.sortiert(liste, nach: .name, aufsteigend: false, ordnerZuerst: true).map(\.name) == ["Zettel", "Archiv", "b.txt", "a.txt"])
    }

    @Test func `S-095 Größe, Datum und Art; bei Gleichstand der Name`() {
        let liste = [Self.e("groß", groesse: 900, tag: 1), Self.e("klein", groesse: 10, tag: 3), Self.e("Ordner", ordner: true, tag: 2),
                     Self.e("auch klein", groesse: 10, tag: 3, art: "PDF")]
        #expect(Dateimanager.sortiert(liste, nach: .groesse).map(\.name) == ["Ordner", "auch klein", "klein", "groß"])
        #expect(Dateimanager.sortiert(liste, nach: .geaendert, aufsteigend: false).map(\.name) == ["auch klein", "klein", "Ordner", "groß"])
        #expect(Dateimanager.sortiert(liste, nach: .art).map(\.name).first == "Ordner")
    }

    @Test func `S-095 versteckt ist, was mit einem Punkt beginnt oder das Merkmal hat`() {
        #expect(Dateimanager.versteckt(name: ".DS_Store", verstecktMerkmal: false))
        #expect(Dateimanager.versteckt(name: "usr", verstecktMerkmal: true))
        #expect(!Dateimanager.versteckt(name: "Rechnung.pdf", verstecktMerkmal: false))
    }

    @Test func `S-095 lesen: ohne Versteckte, Ordner und Verknüpfung auf einen Ordner zum Hineingehen; ohne Rechte kein Zugriff`() throws {
        let fm = FileManager.default
        let basis = fm.temporaryDirectory.appending(path: "Dateimanager-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: basis) }
        try fm.createDirectory(at: basis.appending(path: "Fotos"), withIntermediateDirectories: true)
        try Data("abc".utf8).write(to: basis.appending(path: "Datei 10.txt"))
        try Data("a".utf8).write(to: basis.appending(path: "Datei 2.txt"))
        try Data().write(to: basis.appending(path: ".geheim"))
        try fm.createSymbolicLink(at: basis.appending(path: "Zu den Fotos"), withDestinationURL: basis.appending(path: "Fotos"))
        let liste = try Dateimanager.lesen(basis)
        #expect(liste.map(\.name) == ["Datei 2.txt", "Datei 10.txt", "Fotos", "Zu den Fotos"])
        #expect(liste.map(\.istOrdner) == [false, false, true, true])
        #expect(liste[1].groesse == 3 && liste[2].groesse == nil)
        #expect(try Dateimanager.lesen(basis, versteckteZeigen: true).contains { $0.name == ".geheim" })

        let gesperrt = basis.appending(path: "Gesperrt")
        try fm.createDirectory(at: gesperrt, withIntermediateDirectories: true)
        try fm.setAttributes([.posixPermissions: 0], ofItemAtPath: gesperrt.path)
        defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: gesperrt.path) }
        #expect(throws: (any Error).self) { try Dateimanager.lesen(gesperrt) }
        do { _ = try Dateimanager.lesen(gesperrt) } catch { #expect(Dateimanager.ohneZugriff(error)) }
        do { _ = try Dateimanager.lesen(basis.appending(path: "gibtsnicht")) } catch { #expect(!Dateimanager.ohneZugriff(error)) }
    }

    @Test func `S-095 die Pfadleiste geht von oben bis zum Ordner`() {
        let teile = Dateimanager.pfadteile(URL(fileURLWithPath: "/Users/anna/Dokumente"))
        #expect(teile.map(\.path) == ["/", "/Users", "/Users/anna", "/Users/anna/Dokumente"])
        #expect(Dateimanager.pfadteile(URL(fileURLWithPath: "/")).map(\.path) == ["/"])
    }
}

@Suite("S-096 Vorschaubilder: Speicher mit Grenze")
struct GrenzspeicherTests {
    @Test func `S-096 über der Grenze fliegt das am längsten nicht gebrauchte heraus`() {
        var speicher = Grenzspeicher<String, Int>(grenze: 100)
        speicher.ablegen(1, unter: "a", kosten: 40)
        speicher.ablegen(2, unter: "b", kosten: 40)
        #expect(speicher.holen("a") == 1)
        speicher.ablegen(3, unter: "c", kosten: 40)
        #expect(speicher.holen("b") == nil && speicher.holen("a") == 1 && speicher.holen("c") == 3)
        #expect(speicher.belegt == 80 && speicher.anzahl == 2)
    }

    @Test func `S-096 zu Großes bleibt draußen; neu ablegen ersetzt; leeren gibt alles frei`() {
        var speicher = Grenzspeicher<String, Int>(grenze: 100)
        speicher.ablegen(9, unter: "riesig", kosten: 101)
        #expect(speicher.holen("riesig") == nil && speicher.belegt == 0)
        speicher.ablegen(1, unter: "a", kosten: 30)
        speicher.ablegen(2, unter: "a", kosten: 50)
        #expect(speicher.holen("a") == 2 && speicher.belegt == 50)
        for n in 0..<500 { speicher.ablegen(n, unter: "bild \(n)", kosten: 7) }
        #expect(speicher.belegt <= 100 && speicher.holen("bild 499") == 499)
        speicher.leeren()
        #expect(speicher.anzahl == 0 && speicher.belegt == 0)
    }
}

@Suite("S-104 Dateien suchen")
struct DateiensucheTests {
    @Test func `S-104 Name ohne Rücksicht auf groß, klein und Akzente; Text kleiner Textdateien; Versteckte und Pakete nicht`() throws {
        let fm = FileManager.default
        let basis = fm.temporaryDirectory.appending(path: "Dateisuche-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: basis) }
        try fm.createDirectory(at: basis.appending(path: "Projekte/Garten"), withIntermediateDirectories: true)
        try fm.createDirectory(at: basis.appending(path: "Probe.app/Contents"), withIntermediateDirectories: true)
        try Data("Packliste und Zugzeiten".utf8).write(to: basis.appending(path: "Übersicht Urlaub.txt"))
        try Data("Rechnung".utf8).write(to: basis.appending(path: "Projekte/Garten/Notiz.md"))
        try Data().write(to: basis.appending(path: "Rechnung 2.pdf"))
        try Data().write(to: basis.appending(path: ".rechnung-versteckt"))
        try Data().write(to: basis.appending(path: "Probe.app/Contents/Rechnung.txt"))
        #expect(Dateimanager.ordnerSuche("ubersicht", in: basis).map(\.lastPathComponent) == ["Übersicht Urlaub.txt"])
        #expect(Dateimanager.ordnerSuche("ZUGZEITEN", in: basis).map(\.lastPathComponent) == ["Übersicht Urlaub.txt"])
        #expect(Dateimanager.ordnerSuche("rechnung", in: basis).map(\.lastPathComponent) == ["Notiz.md", "Rechnung 2.pdf"])
        #expect(Dateimanager.ordnerSuche("garten", in: basis).map(\.lastPathComponent) == ["Garten"])
        #expect(Dateimanager.ordnerSuche("  ", in: basis).isEmpty)
    }
}

@Suite("S-105 Tags")
struct TagsTests {
    @Test func `S-105 umschalten: haben es alle, geht es weg, sonst bekommen es alle; Reihenfolge bleibt`() {
        #expect(Dateimanager.tagUmgeschaltet("Rot", vorher: [["Blau"], ["Rot"]]) == [["Blau", "Rot"], ["Rot"]])
        #expect(Dateimanager.tagUmgeschaltet("Rot", vorher: [["Rot", "Blau"], ["Rot"]]) == [["Blau"], []])
    }

    @Test func `S-105 setzen, lesen und finden an echten Dateien`() throws {
        let fm = FileManager.default
        let basis = fm.temporaryDirectory.appending(path: "Tags-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: basis) }
        try fm.createDirectory(at: basis.appending(path: "Unter"), withIntermediateDirectories: true)
        let a = basis.appending(path: "a.txt"), b = basis.appending(path: "Unter/b.txt")
        try Data("a".utf8).write(to: a)
        try Data("b".utf8).write(to: b)
        try Dateimanager.tagsSetzen(["Wichtig"], an: a)
        try Dateimanager.tagsSetzen(["Wichtig", "Arbeit"], an: b)
        #expect(Dateimanager.tags(b) == ["Wichtig", "Arbeit"])
        #expect(Dateimanager.mitTag("Wichtig", in: basis).map(\.lastPathComponent) == ["a.txt", "b.txt"])
        try Dateimanager.tagsSetzen([], an: a)
        #expect(Dateimanager.tags(a).isEmpty && Dateimanager.mitTag("Wichtig", in: basis).map(\.lastPathComponent) == ["b.txt"])
    }
}
