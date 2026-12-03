import Testing
@testable import TagwerkKit

@Suite("Feintuning 14 Systemleiste")
struct SystemleisteTests {
    @Test("Netzwerk: Bytes je Sekunde aus zwei Zählerständen, ein Sprung nach unten gibt 0")
    func rate() {
        let a = Netzzaehler(empfangen: 1_000_000, gesendet: 500_000)
        let b = Netzzaehler(empfangen: 4_600_000, gesendet: 620_000)
        #expect(Systemleiste.rate(vorher: a, nachher: b, sekunden: 3) == Netzrate(runter: 1_200_000, hoch: 40_000))
        #expect(Systemleiste.rate(vorher: b, nachher: a, sekunden: 3) == Netzrate(runter: 0, hoch: 0))
        #expect(Systemleiste.rate(vorher: a, nachher: b, sekunden: 0) == Netzrate(runter: 0, hoch: 0))
    }

    @Test("Netzwerk: lesbare Raten in KB/s und MB/s, dezimal wie im Finder")
    func rateText() {
        Textsprache.locale = .init(identifier: "de_DE")
        #expect(Systemleiste.rate(0) == "0 KB/s")
        #expect(Systemleiste.rate(40_000) == "40 KB/s")
        #expect(Systemleiste.rate(1_234_000) == "1,2 MB/s")
        #expect(Systemleiste.rate(12_400_000) == "12 MB/s")
    }

    @Test("Die Leiste zeigt Prozessor, Arbeitsspeicher, freien Platz und Netzwerk, ohne Messung „–“")
    func werte() {
        Textsprache.locale = .init(identifier: "de_DE")
        let w = Systemwerte(platte: Belegung(belegt: 150_700_000_000, gesamt: 512_110_190_592),
                            speicher: Belegung(belegt: 10_522_669_875, gesamt: 17_179_869_184), prozessor: .anteil(0.12))
        let liste = Systemleiste.werte(w, netz: Netzrate(runter: 1_234_000, hoch: 40_000))
        #expect(liste.map(\.art) == [.prozessor, .speicher, .platte, .netz])
        #expect(liste[0].wert == "12 %")
        #expect(liste[1].wert == "9,8 / 16,0 GB")
        #expect(liste[2].wert == "361,4 GB frei")
        #expect(liste[3].wert == "↓ 1,2 MB/s  ↑ 40 KB/s")
        #expect(liste[2].erklaerung.contains("361,4 GB frei"))
        let leer = Systemleiste.werte(nil, netz: nil)
        #expect(leer.map(\.wert) == ["–", "–", "–", "–"])
    }

    @Test("Was die KI tut, in einem kurzen Text")
    func ki() {
        #expect(Systemleiste.kiTaetigkeit(chatDenkt: false, agenten: 0, artikel: false) == "ruhig")
        #expect(Systemleiste.kiTaetigkeit(chatDenkt: true, agenten: 2, artikel: false) == "Chat antwortet, 2 Agenten laufen")
        #expect(Systemleiste.kiTaetigkeit(chatDenkt: false, agenten: 1, artikel: true) == "1 Agent läuft, liest einen Artikel")
    }
}
