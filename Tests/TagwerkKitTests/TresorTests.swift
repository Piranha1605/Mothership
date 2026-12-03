import Foundation
import Testing
@testable import TagwerkKit

@Suite("Feintuning 7 Tresor")
struct TresorTests {
    @Test("Feintuning 7 viele Lesungen fragen den Schlüsselbund nur einmal")
    func einmalJeStart() {
        let ablage = SpeicherAblage()
        let tresor = Tresor(ablage: ablage)
        #expect(tresor.sichern("a", dienst: "mail", konto: "x@y"))
        for _ in 0..<5 {
            #expect(tresor.lesen(dienst: "mail", konto: "x@y") == .gefunden("a"))
            #expect(tresor.lesen(dienst: "connector", konto: "claude-code") == .keiner)
        }
        #expect(ablage.tresorGelesen == 1)
        #expect(tresor.lesungen == 1)
    }

    @Test("Feintuning 7 ein neuer Start liest, was der alte gesichert hat")
    func neuerStart() {
        let ablage = SpeicherAblage()
        Tresor(ablage: ablage).sichern("geheim", dienst: "connector", konto: "claude-code")
        let danach = Tresor(ablage: ablage)
        #expect(danach.lesen(dienst: "connector", konto: "claude-code") == .gefunden("geheim"))
    }

    @Test("Feintuning 7 die alten Einzeleinträge ziehen einmal um und bleiben liegen")
    func umzug() {
        let ablage = SpeicherAblage()
        ablage.alte = ["mail/a@b": "pw1", "mail/c@d": "pw2", "connector/claude-code": "k"]
        let tresor = Tresor(ablage: ablage)
        #expect(tresor.lesen(dienst: "mail", konto: "c@d") == .gefunden("pw2"))
        #expect(tresor.lesen(dienst: "connector", konto: "claude-code") == .gefunden("k"))
        #expect(ablage.tresor != nil)
        #expect(ablage.alte.count == 3)
        // Nächster Start: nur noch der Tresor, die alten werden nicht mehr gelesen.
        let danach = Tresor(ablage: ablage)
        #expect(danach.lesen(dienst: "mail", konto: "a@b") == .gefunden("pw1"))
        #expect(danach.lesungen == 1)
    }

    @Test("Feintuning 7 gesperrt: kein Überschreiben, erst nach fünf Minuten wieder fragen")
    func gesperrt() {
        let ablage = SpeicherAblage()
        Tresor(ablage: ablage).sichern("alt", dienst: "mail", konto: "x@y")
        ablage.gesperrt = true
        var uhr = Date(timeIntervalSince1970: 0)
        let tresor = Tresor(ablage: ablage, jetzt: { uhr })
        #expect(tresor.lesen(dienst: "mail", konto: "x@y") == .gesperrt)
        #expect(!tresor.sichern("neu", dienst: "mail", konto: "x@y"))
        #expect(tresor.lesungen == 1)
        ablage.gesperrt = false
        uhr = uhr.addingTimeInterval(60)
        #expect(tresor.lesen(dienst: "mail", konto: "x@y") == .gesperrt)
        #expect(tresor.lesungen == 1)
        uhr = uhr.addingTimeInterval(Tresor.wartenNachSperre)
        #expect(tresor.lesen(dienst: "mail", konto: "x@y") == .gefunden("alt"))
    }

    @Test("Feintuning 7 ein unlesbarer Tresor wird nicht überschrieben")
    func unlesbar() {
        let ablage = SpeicherAblage()
        ablage.tresor = Data("kaputt".utf8)
        let tresor = Tresor(ablage: ablage)
        #expect(tresor.lesen(dienst: "mail", konto: "x@y") == .gesperrt)
        #expect(!tresor.sichern("neu", dienst: "mail", konto: "x@y"))
        #expect(ablage.tresor == Data("kaputt".utf8))
    }

    @Test("Feintuning 7 löschen nimmt das Geheimnis aus dem Tresor und den alten Eintrag weg")
    func loeschen() {
        let ablage = SpeicherAblage()
        ablage.alte = ["mail/a@b": "pw1"]
        let tresor = Tresor(ablage: ablage)
        tresor.sichern("pw2", dienst: "mail", konto: "c@d")
        tresor.loeschen(dienst: "mail", konto: "a@b")
        #expect(tresor.lesen(dienst: "mail", konto: "a@b") == .keiner)
        #expect(ablage.alte.isEmpty)
        #expect(Tresor(ablage: ablage).lesen(dienst: "mail", konto: "c@d") == .gefunden("pw2"))
    }
}
