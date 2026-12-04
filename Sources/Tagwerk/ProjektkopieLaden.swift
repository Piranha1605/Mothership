import Foundation
import Synchronization
import TagwerkKit

/// Holt das Archiv eines GitHub-Repos durch die Internetpforte und legt die sicheren Textdateien in eine private Kopie.
/// `zuGross`: die Liste des Archivs überschreitet die Grenzen fürs Entpacken (`Projektkopie.Entpackgrenzen`).
enum ProjektkopieFehler: Error { case keinZweig, entpacken, zuGross }

extension AppModel {
    /// Wo die Kopien liegen: Application Support/Mothership/Projektkopien; im Prüflauf neben APP_STORE in /tmp.
    static var projektkopienOrdner: URL {
        if Store.isOverridden, let test = ProcessInfo.processInfo.environment["APP_STORE"] {
            return URL(fileURLWithPath: test + ".projektkopien", isDirectory: true)
        }
        let basis = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return basis.appendingPathComponent("Mothership/Projektkopien", isDirectory: true)
    }

    /// Lädt `repo` ("besitzer/name", Standardzweig) und ersetzt die Kopie `<besitzer>__<name>`. Gibt ihren Ordner zurück.
    /// Vor dem Entpacken prüft die Liste des Archivs `grenzen`; darüber bleibt die alte Kopie (`ProjektkopieFehler.zuGross`).
    func projektkopieAuffrischen(_ repo: String, pforte: Internetpforte,
                                 grenzen: Projektkopie.Entpackgrenzen = .standard) async throws -> URL {
        let info = try await pforte.anfrage(GitHubQuelle.repoURL(repo), zweck: .github, was: "Repo \(repo)")
        guard let zweig = GitHubQuelle.standardzweig(info) else { throw ProjektkopieFehler.keinZweig }
        let archiv = try await pforte.anfrage(GitHubQuelle.archivURL(repo, zweig: zweig), zweck: .github,
                                              was: "Projektkopie \(repo)")
        let ziel = Self.projektkopienOrdner.appendingPathComponent(repo.replacingOccurrences(of: "/", with: "__"), isDirectory: true)
        try await Self.kopieSchreiben(archiv, nach: ziel, grenzen: grenzen)
        return ziel
    }

    nonisolated private static func kopieSchreiben(_ archiv: Data, nach ziel: URL, grenzen: Projektkopie.Entpackgrenzen) async throws {
        // Erst die Liste: zu viele Einträge oder ausgepackt zu groß, dann kommt nichts auf die Platte.
        let liste = Listenzaehler(grenzen: grenzen)
        let pruefung = try await tar(["-tv", "--numeric-owner", "-zf", "-"], archiv: archiv, zeilen: liste.dazu)
        if liste.abgelehnt { throw ProjektkopieFehler.zuGross }
        guard pruefung.status == 0, !pruefung.vorzeitig else { throw ProjektkopieFehler.entpacken }

        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("mothership-kopie-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmp) }
        try await entpacken(archiv, in: tmp)

        let neu = ziel.deletingLastPathComponent().appendingPathComponent(ziel.lastPathComponent + ".neu", isDirectory: true)
        try? fm.removeItem(at: neu)
        try fm.createDirectory(at: neu, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var summe = 0
        try kopieren(von: tmp, wurzel: tmp, nach: neu, summe: &summe)
        try? fm.removeItem(at: ziel)
        try fm.moveItem(at: neu, to: ziel)
    }

    nonisolated private static func entpacken(_ archiv: Data, in ordner: URL) async throws {
        let lauf = try await tar(["-xzf", "-", "--no-same-owner", "-C", ordner.path], archiv: archiv)
        if lauf.schreibfehler { throw ProjektkopieFehler.entpacken }
        if lauf.status == 0 { return }
        // Einziger erlaubter Fehler: tar lehnt Einträge mit „..“ ab (Meldung je Eintrag), entpackt aber den Rest.
        let zeilen = lauf.fehler.split(whereSeparator: \.isNewline).map(String.init)
        let nurAbgelehnt = !zeilen.isEmpty && zeilen.allSatisfy {
            $0.contains(": Path contains '..'") || $0 == "tar: Error exit delayed from previous errors."
        }
        guard lauf.status == 1, nurAbgelehnt else { throw ProjektkopieFehler.entpacken }
    }

    /// Startet `/usr/bin/tar` mit dem Archiv auf stdin (geschrieben aus eigenem Faden). `zeilen` bekommt die Ausgabe Zeile
    /// für Zeile; gibt es false zurück, endet tar vorzeitig. Nach `zeit` endet tar mit `.entpacken`, ein Stopp beendet es
    /// sofort. Wartet nicht mit `waitUntilExit` (das hängt auf Fäden des Swift-Pools manchmal, wenn tar schnell endet).
    nonisolated private static func tar(_ argumente: [String], archiv: Data, zeit: Duration = .seconds(300),
                                        zeilen: (@Sendable (String) -> Bool)? = nil) async throws -> Tarlauf {
        let fm = FileManager.default
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
        p.arguments = argumente
        // Die Liste in fester Form (Monatsnamen ohne Leerzeichen), unabhängig von der Sprache der Person.
        p.environment = ["LC_ALL": "C", "PATH": "/usr/bin:/bin"]
        let ein = Pipe(), aus = Pipe()
        let fehlerOrt = fm.temporaryDirectory.appendingPathComponent("mothership-tar-\(UUID().uuidString).err")
        fm.createFile(atPath: fehlerOrt.path, contents: nil)
        defer { try? fm.removeItem(at: fehlerOrt) }
        let fehlerDatei = try FileHandle(forWritingTo: fehlerOrt)
        defer { try? fehlerDatei.close() }
        p.standardInput = ein
        p.standardOutput = zeilen == nil ? FileHandle.nullDevice : aus
        p.standardError = fehlerDatei
        // Endet tar früh (kaputtes Archiv, Liste zu lang), darf das Schreiben Mothership nicht beenden (SIGPIPE).
        _ = fcntl(ein.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        let ende = Tarende(p)
        p.terminationHandler = { _ in ende.melden() }
        do { try p.run() } catch {
            try? ein.fileHandleForWriting.close()
            throw ProjektkopieFehler.entpacken
        }
        let schreiber = ein.fileHandleForWriting
        let schreiben = Task.detached { () -> Bool in
            defer { try? schreiber.close() }
            do { try schreiber.write(contentsOf: archiv) } catch { return false }
            return true
        }
        let wache = Task.detached {
            try? await Task.sleep(for: zeit)
            if !Task.isCancelled { ende.beenden(zeitUm: true) }
        }
        defer { wache.cancel() }
        let leser = aus.fileHandleForReading
        let vorzeitig = await withTaskCancellationHandler { () async -> Bool in
            var vorzeitig = false
            if let zeilen {
                do {
                    for try await zeile in leser.bytes.lines where !zeilen(zeile) {
                        vorzeitig = true
                        ende.beenden()
                        break
                    }
                } catch {}
            }
            await ende.abwarten()
            return vorzeitig
        } onCancel: {
            ende.beenden()
        }
        let geschrieben = await schreiben.value
        try Task.checkCancellation()
        if ende.zeitUm { throw ProjektkopieFehler.entpacken }
        let fehler = (try? String(contentsOf: fehlerOrt, encoding: .utf8)) ?? "?"
        return Tarlauf(status: p.terminationStatus, fehler: fehler, schreibfehler: !geschrieben && !vorzeitig, vorzeitig: vorzeitig)
    }

    /// Geht den entpackten Baum durch und kopiert nur gewöhnliche Dateien; Links werden nie verfolgt, nie kopiert.
    nonisolated private static func kopieren(von ordner: URL, wurzel: URL, nach ziel: URL, summe: inout Int) throws {
        let fm = FileManager.default
        let namen = try fm.contentsOfDirectory(atPath: ordner.path).sorted()
        for name in namen {
            let url = ordner.appendingPathComponent(name)
            let werte = try url.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey, .isDirectoryKey, .fileSizeKey])
            if werte.isSymbolicLink == true { continue }
            if werte.isDirectory == true {
                try kopieren(von: url, wurzel: wurzel, nach: ziel, summe: &summe)
                continue
            }
            guard werte.isRegularFile == true, let groesse = werte.fileSize, groesse <= Projektkopie.dateiGrenze,
                  summe + groesse <= Projektkopie.gesamtGrenze else { continue }
            let relativ = String(url.path.dropFirst(wurzel.path.count + 1))
            // Der erste Teil ist der Ordner „repo-zweig“ im Archiv; sichererPfad nimmt ihn weg.
            guard let rest = Projektkopie.sichererPfad(relativ) else { continue }
            guard let daten = try? Data(contentsOf: url), Projektkopie.istText(name: name, anfang: daten) else { continue }
            let ort = ziel.appendingPathComponent(rest)
            try fm.createDirectory(at: ort.deletingLastPathComponent(), withIntermediateDirectories: true)
            try daten.write(to: ort)
            summe += daten.count
        }
    }
}

/// Wie ein Lauf von tar ausging.
nonisolated private struct Tarlauf {
    let status: Int32
    /// Was tar auf stderr schrieb.
    let fehler: String
    /// Das Archiv ließ sich nicht ganz nach stdin schreiben (tar endete vorher).
    let schreibfehler: Bool
    /// Mothership hat tar vorzeitig beendet (die Liste war zu lang oder zu groß).
    let vorzeitig: Bool
}

/// Zählt die Liste des Archivs mit, während tar sie schreibt.
nonisolated private final class Listenzaehler: Sendable {
    private let liste: Mutex<Projektkopie.Archivliste>
    init(grenzen: Projektkopie.Entpackgrenzen) { liste = Mutex(Projektkopie.Archivliste(grenzen: grenzen)) }
    var abgelehnt: Bool { liste.withLock { $0.abgelehnt } }
    func dazu(_ zeile: String) -> Bool { liste.withLock { $0.dazu(zeile) } }
}

/// Das Ende eines Laufs von tar: wartet über den terminationHandler, beendet bei Zeit um oder Stopp.
nonisolated private final class Tarende: @unchecked Sendable {
    private let prozess: Process
    private let schloss = NSLock()
    private var beendet = false
    private var _zeitUm = false
    private var warter: CheckedContinuation<Void, Never>?
    init(_ prozess: Process) { self.prozess = prozess }

    var zeitUm: Bool { schloss.withLock { _zeitUm } }

    func abwarten() async {
        await withCheckedContinuation { (w: CheckedContinuation<Void, Never>) in
            let schon = schloss.withLock { () -> Bool in
                if beendet { return true }
                warter = w
                return false
            }
            if schon { w.resume() }
        }
    }

    func melden() {
        let w = schloss.withLock { () -> CheckedContinuation<Void, Never>? in
            beendet = true
            defer { warter = nil }
            return warter
        }
        w?.resume()
    }

    func beenden(zeitUm: Bool = false) {
        if zeitUm { schloss.withLock { _zeitUm = true } }
        if prozess.isRunning { prozess.terminate() }
    }
}
