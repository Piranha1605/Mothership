import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-074 Schnell öffnen")
struct SchnelloeffnenTests {
    static let seiten = [WikiEintrag(pfad: "wiki/systeme/router-im-flur.md", titel: "Router im Flur"),
                         WikiEintrag(pfad: "wiki/systeme/netz/fritzbox.md", titel: "FRITZ!Box 6490 Cable"),
                         WikiEintrag(pfad: "wiki/systeme/nas.md", titel: "NAS hinter dem Router"),
                         WikiEintrag(pfad: "wiki/next/next-plan.md", titel: "neXt — Plan"),
                         WikiEintrag(pfad: "wiki/vorlagen/groesse.md", titel: "Größe & Maße"),
                         WikiEintrag(pfad: "wiki/systeme/eurorack.md", titel: "Eurorack Netzteil")]

    @Test func `S-074 Anfang des Titels vor Wortanfang vor Teil, Tippfehler-nah, zuletzt geöffnete bei leerem Feld`() {
        #expect(Schnelloeffnen.treffer("rou", seiten: Self.seiten, zuletzt: []).map(\.titel)
                == ["Router im Flur", "NAS hinter dem Router"])
        #expect(Schnelloeffnen.treffer("fritz", seiten: Self.seiten, zuletzt: []).map(\.titel) == ["FRITZ!Box 6490 Cable"])
        #expect(Schnelloeffnen.treffer("GROESSE", seiten: Self.seiten, zuletzt: []).map(\.titel) == ["Größe & Maße"])
        // Buchstaben in Folge: „rtr“ findet den Router (nah an Tippfehlern), hinter allem anderen.
        #expect(Schnelloeffnen.treffer("rtr", seiten: Self.seiten, zuletzt: []).map(\.titel).first == "Router im Flur")
        // Mehrere Wörter: „im flur“ beginnt ein Wort im Titel und steht vor einem bloßen Teil („rim flur“ gibt es nicht).
        let zwei = [WikiEintrag(pfad: "wiki/a.md", titel: "Abschwim flurig"), WikiEintrag(pfad: "wiki/b.md", titel: "Router im Flur")]
        #expect(Schnelloeffnen.treffer("im flur", seiten: zwei, zuletzt: []).map(\.titel) == ["Router im Flur", "Abschwim flurig"])
        #expect(Schnelloeffnen.treffer("xyz", seiten: Self.seiten, zuletzt: []).isEmpty)
        // Leer: zuletzt geöffnete zuerst (in ihrer Reihenfolge), dann die übrigen nach Titel.
        let leer = Schnelloeffnen.treffer("", seiten: Self.seiten, zuletzt: ["wiki/next/next-plan.md", "wiki/systeme/nas.md", "weg.md"])
        #expect(leer.prefix(3).map(\.titel) == ["neXt — Plan", "NAS hinter dem Router", "Eurorack Netzteil"])
        #expect(leer.count == Self.seiten.count)
    }
}
