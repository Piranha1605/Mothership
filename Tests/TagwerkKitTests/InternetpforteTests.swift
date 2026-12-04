import Foundation
import Synchronization
import Testing
@testable import TagwerkKit

/// Ersatz für das Netz an der Systemgrenze: zählt, was rausgehen würde.
private final class Zaehler: Transport {
    private let zustand = Mutex<(urls: [URL], fehler: URLError?)>(([], nil))

    var urls: [URL] { zustand.withLock { $0.urls } }
    func fehler(_ fehler: URLError?) { zustand.withLock { $0.fehler = fehler } }

    func laden(_ url: URL) async throws -> Data {
        let fehler = zustand.withLock { z -> URLError? in
            z.urls.append(url)
            return z.fehler
        }
        if let fehler { throw fehler }
        return Data("{}".utf8)
    }
}

@MainActor
@Suite("S-014 Internetpforte")
struct InternetpforteTests {
    let url = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=53.55&longitude=9.99")!
    let jetzt = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("S-014 Ohne Erlaubnis für einen Zweck geht keine Anfrage raus; jede Anfrage landet im Internet-Protokoll mit Zweck, Ziel und Zeit")
    func erlaubnisUndProtokoll() async throws {
        let netz = Zaehler()
        let pforte = Internetpforte(transport: netz, erlaubnisse: [.wetter: .verboten], uhr: { jetzt })
        await #expect(throws: InternetFehler.nichtErlaubt(.wetter)) {
            try await pforte.anfrage(url, zweck: .wetter, was: "Ort Hamburg")
        }
        #expect(netz.urls.isEmpty)
        #expect(pforte.protokoll.isEmpty)

        pforte.setzen(.wetter, .erlaubt)
        _ = try await pforte.anfrage(url, zweck: .wetter, was: "Ort Hamburg")
        #expect(netz.urls == [url])
        let eintrag = try #require(pforte.protokoll.first)
        #expect(eintrag.zweck == .wetter && eintrag.ziel == "api.open-meteo.com" && eintrag.was == "Ort Hamburg")
        #expect(eintrag.wann == jetzt && eintrag.ausgang == .fertig && eintrag.adresse == url.absoluteString)
        #expect(pforte.laufend == 0 && pforte.gesendet == 1)
    }

    @Test("S-014 Ein Zweck darf nur an seine eigenen Ziele senden, nur verschlüsselt")
    func nurEigeneZiele() async {
        let netz = Zaehler()
        let pforte = Internetpforte(transport: netz, erlaubnisse: [.wetter: .erlaubt])
        await #expect(throws: InternetFehler.falschesZiel("example.com")) {
            try await pforte.anfrage(URL(string: "https://example.com/x")!, zweck: .wetter, was: "Ort Hamburg")
        }
        await #expect(throws: InternetFehler.falschesZiel("api.open-meteo.com")) {
            try await pforte.anfrage(URL(string: "http://api.open-meteo.com/x")!, zweck: .wetter, was: "Ort Hamburg")
        }
        #expect(netz.urls.isEmpty && pforte.protokoll.isEmpty)
    }

    @Test("S-014 Beim ersten Mal fragt Mothership einmal; weitere Anfragen warten auf dieselbe Antwort, die gemerkt wird")
    func ersteFrage() async throws {
        let netz = Zaehler()
        var gefragt: [Zweck] = []
        var gemerkt = ""
        let pforte = Internetpforte(transport: netz)
        pforte.fragen = { zweck in
            gefragt.append(zweck)
            try? await Task.sleep(for: .milliseconds(50))
            return true
        }
        pforte.merken = { gemerkt = Internetpforte.text($0) }
        async let a = pforte.anfrage(url, zweck: .wetter, was: "Ort Hamburg")
        async let b = pforte.anfrage(url, zweck: .wetter, was: "Ort Hamburg")
        _ = try await (a, b)
        #expect(gefragt == [.wetter])
        #expect(netz.urls.count == 2 && gemerkt == "wetter=erlaubt")
    }

    @Test("S-014 Ein Nein wird gemerkt und nicht wieder gefragt")
    func nein() async {
        let netz = Zaehler()
        var gefragt = 0
        let pforte = Internetpforte(transport: netz)
        pforte.fragen = { _ in gefragt += 1; return false }
        _ = try? await pforte.anfrage(url, zweck: .wetter, was: "Ort Hamburg")
        _ = try? await pforte.anfrage(url, zweck: .wetter, was: "Ort Hamburg")
        #expect(gefragt == 1 && pforte.erlaubnis(.wetter) == .verboten && netz.urls.isEmpty)
    }

    @Test("S-014 Ohne Netz steht „keine Verbindung“ im Protokoll, andere Fehler als fehlgeschlagen")
    func fehler() async {
        let netz = Zaehler()
        let pforte = Internetpforte(transport: netz, erlaubnisse: [.wetter: .erlaubt], uhr: { jetzt })
        netz.fehler(URLError(.notConnectedToInternet))
        await #expect(throws: InternetFehler.keineVerbindung) {
            try await pforte.anfrage(url, zweck: .wetter, was: "Ort Hamburg")
        }
        #expect(pforte.protokoll.first?.ausgang == .keineVerbindung)
        netz.fehler(URLError(.badServerResponse))
        await #expect(throws: InternetFehler.fehlgeschlagen) {
            try await pforte.anfrage(url, zweck: .wetter, was: "Ort Hamburg")
        }
        #expect(pforte.protokoll.first?.ausgang == .fehlgeschlagen && pforte.laufend == 0)
    }

    @Test("S-014 Das Protokoll behält die letzten 200 Einträge, neueste zuerst")
    func grenze() async throws {
        let pforte = Internetpforte(transport: Zaehler(), erlaubnisse: [.wetter: .erlaubt])
        for i in 0..<205 { _ = try await pforte.anfrage(url, zweck: .wetter, was: "Nr \(i)") }
        #expect(pforte.protokoll.count == 200)
        #expect(pforte.protokoll.first?.was == "Nr 204" && pforte.protokoll.last?.was == "Nr 5")
    }

    @Test("S-014 Erlaubnisse überstehen Speichern und Laden; Unbekanntes fällt weg")
    func speichern() {
        let text = Internetpforte.text([.wetter: .verboten])
        #expect(Internetpforte.erlaubnisse(text) == [.wetter: .verboten])
        #expect(Internetpforte.erlaubnisse("wetter=erlaubt,mond=erlaubt,wetter2=x") == [.wetter: .erlaubt])
        #expect(Internetpforte.erlaubnisse(nil).isEmpty)
    }
}

@MainActor
@Test("S-039 Anfragen von Claude Code stehen im Protokoll, aber nur, wenn Claude Code darf")
func claudeCodeImProtokoll() async {
    let pforte = Internetpforte(transport: KeinNetz())
    #expect(!pforte.eingang(.claudeCode, von: "Claude Code", was: "Termine gelesen"))
    #expect(pforte.protokoll.isEmpty)
    pforte.setzen(.claudeCode, .erlaubt)
    #expect(pforte.eingang(.claudeCode, von: "Claude Code", was: "Termine gelesen"))
    #expect(pforte.protokoll.first?.was == "Termine gelesen" && pforte.protokoll.first?.zweck == .claudeCode && pforte.gesendet == 1)
    // Hinaus schickt Mothership für Claude Code nichts.
    await #expect(throws: InternetFehler.self) {
        _ = try await pforte.anfrage(URL(string: "https://example.com")!, zweck: .claudeCode, was: "x")
    }
}

private struct KeinNetz: Transport {
    func laden(_ url: URL) async throws -> Data { throw URLError(.notConnectedToInternet) }
}


@MainActor
@Test("S-032 E-Mail geht nur zum eingetragenen Server, nur mit Erlaubnis, und steht im Protokoll")
func mailVerbindung() async throws {
    let pforte = Internetpforte(transport: KeinNetz())
    pforte.mailServer = ["imap.gmail.com"]
    // Ein Agent, der von selbst läuft, fragt nicht: ohne Erlaubnis geht nichts.
    await #expect(throws: InternetFehler.nichtErlaubt(.mail)) {
        _ = try await pforte.verbindungBeginnen(.mail, ziel: "imap.gmail.com", adresse: "imap.gmail.com:993", was: "x", fragen: false)
    }
    #expect(pforte.erlaubnis(.mail) == .nieGefragt && pforte.protokoll.isEmpty)
    pforte.setzen(.mail, .erlaubt)
    await #expect(throws: InternetFehler.falschesZiel("imap.boese.example")) {
        _ = try await pforte.verbindungBeginnen(.mail, ziel: "imap.boese.example", adresse: "", was: "x", fragen: false)
    }
    let id = try await pforte.verbindungBeginnen(.mail, ziel: "IMAP.gmail.com", adresse: "imap.gmail.com:993", was: "Neue E-Mails abrufen", fragen: false)
    #expect(pforte.laufend == 1 && pforte.protokoll.first?.ausgang == .laeuft)
    pforte.verbindungBeenden(id, .fertig)
    #expect(pforte.laufend == 0 && pforte.protokoll.first?.ausgang == .fertig && pforte.protokoll.first?.zweck == .mail)
}


@MainActor
@Test("Quellen: GitHub darf nur an api.github.com und codeload.github.com, ohne Weiterleitung, mit Protokoll")
func githubPforte() async throws {
    final class Netz: Transport, @unchecked Sendable {
        var ohne = 0, mit = 0
        func laden(_ url: URL) async throws -> Data { mit += 1; return Data("{}".utf8) }
        func ladenOhneWeiterleitung(_ url: URL) async throws -> Data { ohne += 1; return Data("{}".utf8) }
    }
    #expect(Zweck.github.erlaubt("api.github.com"))
    #expect(Zweck.github.erlaubt("codeload.github.com"))
    #expect(!Zweck.github.erlaubt("github.com"))
    #expect(!Zweck.github.erlaubt("evil.api.github.com"))
    let netz = Netz()
    let pforte = Internetpforte(transport: netz, erlaubnisse: [.github: .erlaubt])
    _ = try await pforte.anfrage(URL(string: "https://api.github.com/repos/a/b/releases")!, zweck: .github, was: "Quellen beobachten")
    #expect(netz.ohne == 1 && netz.mit == 0)
    #expect(pforte.protokoll.first?.zweck == .github && pforte.protokoll.first?.ziel == "api.github.com")
    await #expect(throws: InternetFehler.falschesZiel("api.github.com")) {
        _ = try await pforte.anfrage(URL(string: "http://api.github.com/repos/a/b")!, zweck: .github, was: "x")
    }
    #expect(netz.ohne == 1)
}

@MainActor
@Test("Quellen archivGrenze: Archive von codeload.github.com bis 200 MB, alles andere ohne Weiterleitung bis 10 MB")
func archivGrenze() async throws {
    final class Netz: Transport, @unchecked Sendable {
        var grenzen: [String: Int] = [:]
        func laden(_ url: URL) async throws -> Data { Data() }
        func ladenOhneWeiterleitung(_ url: URL, hoechstens: Int) async throws -> Data {
            grenzen[url.host() ?? ""] = hoechstens
            return Data("{}".utf8)
        }
    }
    let netz = Netz()
    let pforte = Internetpforte(transport: netz, erlaubnisse: [.github: .erlaubt])
    _ = try await pforte.anfrage(URL(string: "https://api.github.com/repos/a/b")!, zweck: .github, was: "x")
    _ = try await pforte.anfrage(URL(string: "https://codeload.github.com/a/b/tar.gz/main")!, zweck: .github, was: "x")
    #expect(netz.grenzen == ["api.github.com": 10_000_000, "codeload.github.com": 200_000_000])
    #expect(Internetpforte.grenze(.mail, URL(string: "https://codeload.github.com/x")!) == 10_000_000)
}

@Test("Quellen gesammelt: bricht ab, sobald mehr als die Grenze kommt oder angekündigt ist")
func gesammeltMitGrenze() async throws {
    struct Strom: AsyncSequence, AsyncIteratorProtocol {
        var rest: Int
        mutating func next() async -> UInt8? {
            guard rest > 0 else { return nil }
            rest -= 1
            return UInt8(rest % 256)
        }
        func makeAsyncIterator() -> Strom { self }
    }
    func strom(_ n: Int) -> Strom { Strom(rest: n) }
    #expect(try await gesammelt(strom(10), erwartet: -1, grenze: 10).count == 10)
    await #expect(throws: URLError.self) { _ = try await gesammelt(strom(11), erwartet: -1, grenze: 10) }
    await #expect(throws: URLError.self) { _ = try await gesammelt(strom(1), erwartet: 11, grenze: 10) }
    // Ein Archiv über 10 MB geht durch, wenn die Grenze es erlaubt.
    #expect(try await gesammelt(strom(12_000_000), erwartet: 12_000_000, grenze: 200_000_000).count == 12_000_000)
}

