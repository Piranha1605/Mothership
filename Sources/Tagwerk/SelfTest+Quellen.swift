import Foundation
import Synchronization
import TagwerkKit

/// Ersatz-Netz für „Quellen beobachten“: liefert nur, was der Prüflauf vorgibt; nie das echte Netz. Hält wie das echte
/// Netz die Grenze ein, die die Pforte je Anfrage vorgibt, und merkt sie sich je Rechner.
private final class QuellenNetz: Transport {
    let archiv: Data
    private let urls = Mutex<[URL]>([])
    private let grenzen = Mutex<[String: Int]>([:])
    init(archiv: Data) { self.archiv = archiv }
    var angefragt: [URL] { urls.withLock { $0 } }
    var grenze: [String: Int] { grenzen.withLock { $0 } }
    func ladenOhneWeiterleitung(_ url: URL, hoechstens: Int) async throws -> Data {
        grenzen.withLock { $0[url.host() ?? ""] = hoechstens }
        let daten = try await laden(url)
        guard daten.count <= hoechstens else { throw URLError(.dataLengthExceedsMaximum) }
        return daten
    }
    func laden(_ url: URL) async throws -> Data {
        urls.withLock { $0.append(url) }
        switch url.host() {
        case "api.github.com": return Data(#"{"default_branch":"main"}"#.utf8)
        case "codeload.github.com": return archiv
        default: throw URLError(.cannotFindHost)
        }
    }
}

/// Agent „Quellen beobachten“: Projektkopie aus einem Schein-Archiv.
extension SelfTest {
    static func quellen(model: AppModel) async {
        let fm = FileManager.default
        let arbeit = URL(fileURLWithPath: "/tmp/mothership-quellen-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: arbeit) }
        let baum = arbeit.appendingPathComponent("baum", isDirectory: true)
        let repoOrdner = baum.appendingPathComponent("repo-main", isDirectory: true)
        try? fm.createDirectory(at: repoOrdner.appendingPathComponent("videos"), withIntermediateDirectories: true)
        try? Data(#"{"name":"x"}"#.utf8).write(to: repoOrdner.appendingPathComponent("hacs.json"))
        try? Data([0, 1, 2, 3]).write(to: repoOrdner.appendingPathComponent("videos/film.mp4"))
        try? fm.createSymbolicLink(atPath: repoOrdner.appendingPathComponent("link").path, withDestinationPath: "/etc/hosts")
        let raus = "ausserhalb-\(getpid()).txt"
        try? Data("raus".utf8).write(to: baum.appendingPathComponent(raus))
        // Der Entpack-Ordner liegt direkt im Temp-Ordner; „repo-main/../../“ führt aus ihm heraus in dessen Elternordner.
        let ausserhalbOrt = fm.temporaryDirectory.appendingPathComponent(raus)
        try? fm.removeItem(at: ausserhalbOrt)
        defer { try? fm.removeItem(at: ausserhalbOrt) }

        let tar = arbeit.appendingPathComponent("archiv.tar.gz")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
        // -P erlaubt den Eintrag „repo-main/../../ausserhalb-<pid>.txt“, den -s macht.
        p.arguments = ["-czPf", tar.path, "-C", baum.path, "-s", "|^\(raus)$|repo-main/../../\(raus)|",
                       "repo-main", raus]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
        p.waitUntilExit()
        let archiv = (try? Data(contentsOf: tar)) ?? Data()
        check("Quellen: das Schein-Archiv ist gebaut", p.terminationStatus == 0 && !archiv.isEmpty, "tar \(p.terminationStatus)")
        let liste = Process()
        liste.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
        liste.arguments = ["-tzf", tar.path]
        let listeAus = Pipe()
        liste.standardOutput = listeAus
        liste.standardError = FileHandle.nullDevice
        try? liste.run()
        let eintraege = String(decoding: listeAus.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        liste.waitUntilExit()
        check("Quellen: das Archiv enthält den Eintrag, der aus dem Entpack-Ordner herausführt",
              eintraege.split(separator: "\n").contains("repo-main/../../\(raus)"), eintraege)

        let netz = QuellenNetz(archiv: archiv)
        let pforte = Internetpforte(transport: netz, erlaubnisse: [.github: .erlaubt])
        let kopie: URL?
        do { kopie = try await model.projektkopieAuffrischen("besitzer/name", pforte: pforte) } catch {
            check("Quellen: Projektkopie holen", false, "\(error)")
            return
        }
        guard let kopie else { return }
        let dateien = (fm.enumerator(atPath: kopie.path)?.allObjects as? [String] ?? []).sorted()
        check("Quellen: die Kopie liegt unter „besitzer__name“ im Prüf-Ordner",
              kopie.lastPathComponent == "besitzer__name" && kopie.path.hasPrefix(AppModel.projektkopienOrdner.path))
        check("Quellen: die Kopie enthält nur hacs.json (kein Binärfile, kein Link)", dateien == ["hacs.json"], "\(dateien)")
        check("Quellen: kein Eintrag außerhalb des Kopie-Ordners",
              !fm.fileExists(atPath: ausserhalbOrt.path)
                  && !fm.fileExists(atPath: kopie.deletingLastPathComponent().appendingPathComponent(raus).path)
                  && !fm.fileExists(atPath: kopie.appendingPathComponent(raus).path))
        check("Quellen: der Abruf ging durch die Pforte (Zweck GitHub, zwei Anfragen, Protokoll)",
              netz.angefragt.count == 2 && pforte.protokoll.count == 2 && pforte.protokoll.allSatisfy { $0.zweck == .github })

        // Eine zweite Auffrischung ersetzt die Kopie, ohne Reste.
        try? Data("alt".utf8).write(to: kopie.appendingPathComponent("rest.txt"))
        _ = try? await model.projektkopieAuffrischen("besitzer/name", pforte: pforte)
        check("Quellen: Auffrischen ersetzt die frühere Kopie", !fm.fileExists(atPath: kopie.appendingPathComponent("rest.txt").path)
              && fm.fileExists(atPath: kopie.appendingPathComponent("hacs.json").path))

        // Ein abgeschnittenes Archiv scheitert und lässt die gute Kopie unberührt.
        try? Data("bleibt".utf8).write(to: kopie.appendingPathComponent("rest.txt"))
        let halb = QuellenNetz(archiv: archiv.prefix(archiv.count / 2))
        let halbePforte = Internetpforte(transport: halb, erlaubnisse: [.github: .erlaubt])
        var halbFehler = false
        do { _ = try await model.projektkopieAuffrischen("besitzer/name", pforte: halbePforte) } catch { halbFehler = true }
        check("Quellen: ein abgeschnittenes Archiv scheitert und lässt die frühere Kopie unberührt",
              halbFehler && fm.fileExists(atPath: kopie.appendingPathComponent("rest.txt").path)
                  && fm.fileExists(atPath: kopie.appendingPathComponent("hacs.json").path))
        try? fm.removeItem(at: kopie.appendingPathComponent("rest.txt"))

        await quellenGrossesArchiv(model: model, arbeit: arbeit)
        await quellenSperre()
        await quellenScheinClaude(kopie: kopie)
        await quellenLauf(model: model)
        try? fm.removeItem(at: AppModel.projektkopienOrdner)
    }

    /// Ein Archiv über 10 MB (ein Video aus Zufallsbytes, kaum zu packen, wie im Projekt HATS): die Kopie gelingt, das
    /// Video kommt nicht hinein. Über den Grenzen fürs Entpacken bleibt die alte Kopie, mit eigenem Fehler.
    private static func quellenGrossesArchiv(model: AppModel, arbeit: URL) async {
        let fm = FileManager.default
        let repo = arbeit.appendingPathComponent("gross/repo-main", isDirectory: true)
        try? fm.createDirectory(at: repo.appendingPathComponent("videos"), withIntermediateDirectories: true)
        try? Data(#"{"name":"gross"}"#.utf8).write(to: repo.appendingPathComponent("hacs.json"))
        var fuellung = [UInt8](repeating: 0, count: 12_000_000)
        arc4random_buf(&fuellung, fuellung.count)
        try? Data(fuellung).write(to: repo.appendingPathComponent("videos/film.mp4"))
        let tar = arbeit.appendingPathComponent("gross.tar.gz")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
        p.arguments = ["-czf", tar.path, "-C", repo.deletingLastPathComponent().path, "repo-main"]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
        p.waitUntilExit()
        let archiv = (try? Data(contentsOf: tar)) ?? Data()
        check("Quellen grossesArchiv: das Schein-Archiv ist größer als 10 MB", archiv.count > 10_000_000, "\(archiv.count) Bytes")

        let netz = QuellenNetz(archiv: archiv)
        let pforte = Internetpforte(transport: netz, erlaubnisse: [.github: .erlaubt])
        let kopie: URL
        do { kopie = try await model.projektkopieAuffrischen("besitzer/gross", pforte: pforte) } catch {
            return check("Quellen grossesArchiv: ein Archiv über 10 MB lässt sich holen", false, "\(error)")
        }
        let dateien = (fm.enumerator(atPath: kopie.path)?.allObjects as? [String] ?? []).sorted()
        check("Quellen grossesArchiv: ein Archiv über 10 MB lässt sich holen, das Video kommt nicht in die Kopie",
              dateien == ["hacs.json"], "\(dateien)")
        check("Quellen grossesArchiv: das Archiv darf 200 MB haben, Antworten von api.github.com 10 MB",
              netz.grenze == ["codeload.github.com": 200_000_000, "api.github.com": 10_000_000], "\(netz.grenze)")

        // Über den Grenzen fürs Entpacken (Summe oder Zahl der Einträge): abgelehnt, die alte Kopie bleibt.
        try? Data("bleibt".utf8).write(to: kopie.appendingPathComponent("rest.txt"))
        for (name, grenzen) in [("ausgepackt größer als 1 MB", Projektkopie.Entpackgrenzen(bytes: 1_000_000, eintraege: 50_000)),
                                ("mehr als 2 Einträge", Projektkopie.Entpackgrenzen(bytes: 1_000_000_000, eintraege: 2))] {
            var fehler: Error?
            do { _ = try await model.projektkopieAuffrischen("besitzer/gross", pforte: pforte, grenzen: grenzen) } catch { fehler = error }
            check("Quellen grossesArchiv: \(name) wird nicht entpackt (zuGross), die frühere Kopie bleibt",
                  (fehler as? ProjektkopieFehler) == .zuGross && fm.fileExists(atPath: kopie.appendingPathComponent("rest.txt").path)
                      && fm.fileExists(atPath: kopie.appendingPathComponent("hacs.json").path), "\(String(describing: fehler))")
        }
        try? fm.removeItem(at: kopie)
    }

    /// Das Schein-Claude mit den Lesewerkzeugen in der Kopie, in der Sperre: es sieht nur Read, Grep und Glob und die
    /// Dateien der Kopie und antwortet auf QUELLEN-Fragen wie `--output-format json`.
    static func quellenScheinClaude(kopie: URL) async {
        guard let schein = TestDaten.scheinClaude() else { return check("Quellen: Schein-Claude angelegt", false) }
        let home = NSHomeDirectory()
        let umgebung = ClaudeAbo.umgebung(ProcessInfo.processInfo.environment, ort: schein)
        let frei = (try? Claudesperre.erlaubtLesen(ort: schein, home: home, pfad: umgebung["PATH"])) ?? []
        let sperre = Claudesperre.profil(kopie: kopie.path, home: home, erlaubtLesen: frei)
        for frage in ["QUELLEN-VORAUSWAHL\nProjekt x", "QUELLEN-PRUEFUNG\nProjekt x"] {
            let aus = await lauf(schein, ClaudeAbo.leseArgumente, eingabe: frage, ordner: kopie, sperre: sperre) ?? ""
            let zeile = aus.split(separator: "\n").last.map(String.init) ?? ""
            check("Quellen: Schein-Claude (\(frage.prefix(while: { $0 != "\n" }))) sieht nur Read, Grep, Glob und die Kopie, Antwort im JSON von Claude Code",
                  ClaudeAbo.antwortText(Data(zeile.utf8)) == "[]" && zeile.contains("WERKZEUGE=Read,Grep,Glob")
                      && zeile.contains("ORDNER=hacs.json "), aus)
        }
        check("Quellen: die Kopie bleibt nach dem Lauf von Claude", FileManager.default.fileExists(atPath: kopie.appendingPathComponent("hacs.json").path))
    }
}
