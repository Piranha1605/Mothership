import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-029 Sprechen")
struct SprechenTests {
    let gut = Tonformat(abtastrate: 48_000, kanaele: 1)

    @Test("S-029 Kein Mikrofon oder ungültiges Format wird als eigener Zustand erkannt")
    func zustaende() {
        #expect(Sprechpruefung.zustand(mikrofon: false, zugriff: .erlaubt, format: gut, sprache: .bereit, modell: true) == .keinMikrofon)
        #expect(Sprechpruefung.zustand(mikrofon: true, zugriff: .erlaubt, format: Tonformat(abtastrate: 0, kanaele: 1), sprache: .bereit, modell: true)
                == .ungueltigesFormat)
        #expect(Sprechpruefung.zustand(mikrofon: true, zugriff: .erlaubt, format: Tonformat(abtastrate: 48_000, kanaele: 0), sprache: .bereit, modell: true)
                == .ungueltigesFormat)
        #expect(Sprechpruefung.zustand(mikrofon: true, zugriff: .erlaubt, format: nil, sprache: .bereit, modell: true) == .ungueltigesFormat)
        // Die anderen Zustände: abgelehnt, noch nicht gefragt, Sprachpaket fehlt, Sprache nicht möglich, kein Modell, bereit.
        #expect(Sprechpruefung.zustand(mikrofon: true, zugriff: .abgelehnt, format: gut, sprache: .bereit, modell: true) == .keinZugriff)
        #expect(Sprechpruefung.zustand(mikrofon: true, zugriff: .nieGefragt, format: gut, sprache: .bereit, modell: true) == .bereit)
        #expect(Sprechpruefung.zustand(mikrofon: true, zugriff: .erlaubt, format: gut, sprache: .mussGeladenWerden, modell: true) == .sprachpaketFehlt)
        #expect(Sprechpruefung.zustand(mikrofon: true, zugriff: .erlaubt, format: gut, sprache: .nichtMoeglich, modell: true) == .spracheNichtMoeglich)
        #expect(Sprechpruefung.zustand(mikrofon: true, zugriff: .erlaubt, format: gut, sprache: .wirdGeladen, modell: true) == .sprachpaketLaedt)
        #expect(Sprechpruefung.zustand(mikrofon: true, zugriff: .erlaubt, format: gut, sprache: .bereit, modell: false) == .keinModell)
        #expect(Sprechpruefung.zustand(mikrofon: true, zugriff: .erlaubt, format: gut, sprache: .bereit, modell: true) == .bereit)
        // Jeder Zustand hat einen Satz in einfachen Worten; „kein Mikrofon“ erklärt, was zu tun ist.
        for z in Sprechzustand.allCases where z != .bereit { #expect(!Sprechpruefung.satz(z).isEmpty) }
        #expect(Sprechpruefung.satz(.keinMikrofon).contains("Mikrofon"))
    }

    @Test("S-029 Gesprochener Text kommt an der richtigen Stelle an, mit Leerzeichen dazwischen")
    func einfuegen() {
        #expect(Sprechpruefung.anhaengen("morgen zehn Uhr", an: "") == "morgen zehn Uhr")
        #expect(Sprechpruefung.anhaengen("Zahnarzt", an: "Morgen 10 Uhr") == "Morgen 10 Uhr Zahnarzt")
        #expect(Sprechpruefung.anhaengen("Zahnarzt", an: "Morgen 10 Uhr ") == "Morgen 10 Uhr Zahnarzt")
        #expect(Sprechpruefung.anhaengen("  ", an: "Hallo") == "Hallo")
    }
}
