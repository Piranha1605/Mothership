import Testing
@testable import TagwerkKit

@Suite("S-013 Systemanzeige")
struct SystemanzeigeTests {
    let platte = Belegung(belegt: 234_500_000_000, gesamt: 512_110_190_592)
    let speicher = Belegung(belegt: 11_811_160_064, gesamt: 17_179_869_184)

    @Test("S-013 Rohwerte des Systems werden in Prozent und lesbare Größen umgerechnet (GB mit einer Nachkommastelle)")
    func umrechnen() {
        #expect(Systemanzeige.anteil(platte) > 0.4578)
        #expect(Systemanzeige.anteil(platte) < 0.4580)
        #expect(Systemanzeige.anteil(Belegung(belegt: 5, gesamt: 0)) == 0)
        #expect(Systemanzeige.anteil(Belegung(belegt: 12, gesamt: 10)) == 1)
        #expect(Systemanzeige.prozent(0.4579) == "46 %")
        #expect(Systemanzeige.prozent(0) == "0 %")
        #expect(Systemanzeige.groesse(512_110_190_592, .dezimal) == "512,1 GB")
        #expect(Systemanzeige.groesse(17_179_869_184, .binaer) == "16,0 GB")
        #expect(Systemanzeige.groesse(0, .dezimal) == "0,0 GB")
        #expect(Systemanzeige.groesse(2_000_398_934_016, .dezimal) == "2,0 TB")
        #expect(Systemanzeige.belegt(platte, .dezimal) == "234,5 von 512,1 GB")
        #expect(Systemanzeige.belegt(Belegung(belegt: 900_000_000_000, gesamt: 2_000_000_000_000), .dezimal)
                == "900,0 GB von 2,0 TB")
    }

    @Test("S-013 Belegter Arbeitsspeicher wie in der Aktivitätsanzeige: Apps ohne Freigebbares, fest belegt, komprimiert")
    func arbeitsspeicher() {
        #expect(Systemanzeige.speicherBelegt(intern: 500_000, freigebbar: 20_000, fest: 150_000, komprimiert: 50_000,
                                             seite: 16_384) == 11_141_120_000)
        #expect(Systemanzeige.speicherBelegt(intern: 10, freigebbar: 20, fest: 0, komprimiert: 0, seite: 16_384) == 0)
    }

    @Test("S-013 Die Prozessorlast ist der Anteil der Takte ohne Leerlauf zwischen zwei Messungen, auch über den Überlauf")
    func prozessor() {
        let vorher = ProzessorTakte(benutzer: 1000, system: 500, leerlauf: 8000, nett: 0)
        let nachher = ProzessorTakte(benutzer: 1300, system: 600, leerlauf: 8600, nett: 0)
        #expect(Systemanzeige.last(vorher: vorher, nachher: nachher) == 0.4)
        #expect(Systemanzeige.last(vorher: vorher, nachher: vorher) == nil)
        // Der Leerlauf-Zähler läuft über: 600 Takte Leerlauf, nicht fast 100 % Last.
        let kurzVorUeberlauf = ProzessorTakte(benutzer: 1000, system: 500, leerlauf: UInt32.max - 99, nett: 0)
        let danach = ProzessorTakte(benutzer: 1300, system: 600, leerlauf: 500, nett: 0)
        #expect(Systemanzeige.last(vorher: kurzVorUeberlauf, nachher: danach) == 0.4)
    }

    @Test("S-013 Die Ringe: ohne Messung „–“, nicht lesbar „nicht verfügbar“, sonst Prozent mit Größe und VoiceOver-Satz")
    func ringe() {
        #expect(Systemanzeige.ringe(nil).map(\.wert) == ["–", "–", "–"])
        let werte = Systemwerte(platte: platte, speicher: nil, prozessor: .anteil(0.23))
        let ringe = Systemanzeige.ringe(werte)
        #expect(ringe.map(\.art) == [.platte, .speicher, .prozessor])
        #expect(ringe.map(\.wert) == ["46 %", "nicht verfügbar", "23 %"])
        #expect(ringe[0].vorlesen == "Festplatte 46 Prozent belegt, 234,5 von 512,1 GB")
        #expect(ringe[1].vorlesen == "Arbeitsspeicher nicht verfügbar")
        #expect(ringe[2].vorlesen == "Prozessor 23 Prozent ausgelastet")
        #expect(Systemanzeige.ringe(Systemwerte(platte: nil, speicher: nil, prozessor: .nochKeiner))[2].wert == "–")
        #expect(Systemanzeige.ringe(Systemwerte(platte: nil, speicher: nil, prozessor: .nichtLesbar))[2].wert == "nicht verfügbar")
    }
}
