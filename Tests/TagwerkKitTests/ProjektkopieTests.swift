import Foundation
import Testing
@testable import TagwerkKit

@Suite("Projektkopie")
struct ProjektkopieTests {
    @Test("Text und Binärdateien werden unterschieden")
    func textUndBinaer() {
        #expect(Projektkopie.istText(name: "a.js", anfang: Data("x".utf8)))
        #expect(!Projektkopie.istText(name: "b.png", anfang: Data("x".utf8)))
        #expect(!Projektkopie.istText(name: "c.txt", anfang: Data([0x61, 0x00, 0x62])))
        #expect(!Projektkopie.istText(name: "d.txt", anfang: Data([0xff, 0xfe, 0xfd])))
    }

    @Test("Pfade im Archiv: erster Teil fällt weg, Gefährliches wird abgelehnt")
    func pfadeImArchiv() {
        #expect(Projektkopie.sichererPfad("glaswerk-styler-main/hacs.json") == "hacs.json")
        #expect(Projektkopie.sichererPfad("r/src/a.js") == "src/a.js")
        #expect(Projektkopie.sichererPfad("x/../../etc/passwd") == nil)
        #expect(Projektkopie.sichererPfad("/abs") == nil)
        #expect(Projektkopie.sichererPfad("x/") == nil)
    }

    @Test("Quellen archivListe: Summe und Zahl der Einträge aus der Liste von tar, über einer Grenze abgelehnt")
    func archivListe() {
        let zeilen = ["drwxrwxr-x  0 0      0           0 Dec  3 22:12 repo-main/",
                      "-rw-rw-r--  0 0      0         137 Dec  3 22:12 repo-main/.gitignore",
                      "-rw-r--r--  0 501    0           3 Dec  3 22:14 repo-main/a b.txt",
                      "lrwxr-xr-x  0 501    0           0 Dec  3 22:14 repo-main/link -> /etc/hosts"]
        var liste = Projektkopie.Archivliste(grenzen: .standard)
        let weiter = zeilen.map { liste.dazu($0) }
        #expect(weiter == [true, true, true, true])
        #expect(liste.eintraege == 4 && liste.bytes == 140 && !liste.abgelehnt)
        // Ausgepackt größer als die Grenze: abgelehnt, sobald die Zeile kommt.
        var gross = Projektkopie.Archivliste(grenzen: Projektkopie.Entpackgrenzen(bytes: 100, eintraege: 10))
        let g = [gross.dazu(zeilen[0]), gross.dazu(zeilen[1])]
        #expect(g == [true, false] && gross.abgelehnt)
        // Mehr Einträge als erlaubt.
        var viele = Projektkopie.Archivliste(grenzen: Projektkopie.Entpackgrenzen(bytes: 1000, eintraege: 2))
        let v = [viele.dazu(zeilen[0]), viele.dazu(zeilen[2]), viele.dazu(zeilen[3])]
        #expect(v == [true, true, false] && viele.abgelehnt)
        // Eine Datei ohne lesbare Größe gilt als zu groß; eine riesige Zahl läuft nicht über.
        var kaputt = Projektkopie.Archivliste(grenzen: .standard)
        let k = kaputt.dazu("-rw-r--r-- kaputt")
        #expect(!k && kaputt.unlesbar)
        var riesig = Projektkopie.Archivliste(grenzen: .standard)
        _ = riesig.dazu("-rw-r--r--  0 0 0 \(Int.max) Dec  3 22:12 r/a")
        let r = riesig.dazu("-rw-r--r--  0 0 0 5 Dec  3 22:12 r/b")
        #expect(!r && riesig.bytes == Int.max)
        #expect(Projektkopie.Entpackgrenzen.standard == Projektkopie.Entpackgrenzen(bytes: 1_000_000_000, eintraege: 50_000))
        #expect(Projektkopie.archivGrenze == 200_000_000)
    }
}
