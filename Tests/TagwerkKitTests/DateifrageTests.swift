import Foundation
import Testing
@testable import TagwerkKit

@Suite("S-107 Dateien der KI zeigen")
struct DateifrageTests {
    let privat = ["/Users/x/Wiki/files/privat", "/Users/x/Steuer"]

    @Test func `S-107 der private Ordner geht an keine KI, auch nicht an die auf dem Mac`() {
        for claude in [false, true] {
            #expect(Dateifrage.sperre(pfad: "/Users/x/Wiki/files/privat/Konto.pdf", privat: privat, claude: claude, automatisch: false) == .privat)
            #expect(Dateifrage.sperre(pfad: "/Users/x/Steuer/2025/Bescheid.pdf", privat: privat, claude: claude, automatisch: false) == .privat)
            // Groß und klein wie im Dateisystem des Mac egal.
            #expect(Dateifrage.sperre(pfad: "/users/x/steuer", privat: privat, claude: claude, automatisch: false) == .privat)
        }
        // Ein Ordner, der nur so anfängt, ist nicht privat.
        #expect(Dateifrage.sperre(pfad: "/Users/x/Steuerberater/Brief.txt", privat: privat, claude: true, automatisch: false) == nil)
    }

    @Test func `S-107 Secrets: Schlüsseldateien nie, Text mit Schlüssel nicht zu Claude`() {
        for pfad in ["/Users/x/.ssh/id_ed25519", "/Users/x/Projekt/.env", "/Users/x/Projekt/.env.local", "/Users/x/secrets/a.txt",
                     "/Users/x/zert.pem", "/Users/x/Library/Keychains/login.keychain-db", "/Users/x/.netrc"] {
            #expect(Dateifrage.sperre(pfad: pfad, privat: [], claude: false, automatisch: false) == .geheimnis, "\(pfad)")
        }
        let text = "Zugang\napi_key = sk-ant-abcdefghijklmnop1234"
        #expect(Dateifrage.textSperre(text, claude: true) == .geheimnis)
        #expect(Dateifrage.textSperre(text, claude: false) == nil)
        #expect(Dateifrage.textSperre("Einkaufsliste: Milch", claude: true) == nil)
    }

    @Test func `S-107 Claude bekommt Dateien nur nach „KI fragen“, nie von selbst`() {
        #expect(Dateifrage.sperre(pfad: "/Users/x/Brief.txt", privat: [], claude: true, automatisch: true) == .claudeNurGefragt)
        #expect(Dateifrage.sperre(pfad: "/Users/x/Brief.txt", privat: [], claude: true, automatisch: false) == nil)
        #expect(Dateifrage.sperre(pfad: "/Users/x/Brief.txt", privat: [], claude: false, automatisch: true) == nil)
    }

    @Test func `S-107 die Anweisungen nennen jede Datei und kürzen lange Texte`() {
        let lang = String(repeating: "Wort ", count: 2_000)
        let anweisungen = Dateifrage.anweisungen([.init(name: "a.txt", text: "Zugzeiten: 7:12"), .init(name: "b.txt", text: lang)], grenze: 1_000)
        #expect(anweisungen.contains("a.txt") && anweisungen.contains("Zugzeiten: 7:12") && anweisungen.contains("b.txt"))
        #expect(anweisungen.count < 1_800)
        #expect(anweisungen.contains(Dateifrage.gekuerztHinweis))
    }

    @Test func `S-107 die Einstellung lädt mit Vorgabe „nur wenn ich frage“`() throws {
        let alt = try JSONDecoder().decode(KIEinstellungen.self, from: Data(#"{"an":true}"#.utf8))
        #expect(alt.dateienZeigen == .nurGefragt && alt.privateOrdner.isEmpty)
        var neu = KIEinstellungen()
        neu.dateienZeigen = .immer
        neu.privateOrdner = ["/Users/x/Steuer"]
        let zurueck = try JSONDecoder().decode(KIEinstellungen.self, from: JSONEncoder().encode(neu))
        #expect(zurueck == neu)
    }
}
