import Foundation
import TagwerkKit

/// Agent „Quellen beobachten“: die Sperre des Betriebssystems um Claude Code, echt mit `/usr/bin/sandbox-exec`.
extension SelfTest {
    /// Startet ein Programm so, wie Mothership Claude Code startet (`ClaudeLauf.zeilen`, Arbeitsordner `ordner`, auf
    /// Wunsch in der Sperre). Die Ausgabe; nil, wenn das Programm scheitert.
    static func lauf(_ ort: String, _ argumente: [String], eingabe: String = "", ordner: URL,
                             sperre: String?) async -> String? {
        var text = ""
        do {
            for try await zeile in ClaudeLauf.zeilen(ort: ort, argumente: argumente, eingabe: eingabe, zeit: .seconds(15),
                                                     arbeitsordner: ordner, sperre: sperre) { text += zeile + "\n" }
        } catch {
            return nil
        }
        return text
    }

    /// Die Sperre des Betriebssystems, echt mit `/usr/bin/sandbox-exec` (ohne Claude): Lesen nur in der Kopie, kein
    /// Schreiben in ihr und im Home-Ordner (außer `~/.claude`), keine Verläufe aus `~/.claude`, kein Netz außer Port 443.
    static func quellenSperre() async {
        let fm = FileManager.default
        let home = NSHomeDirectory()
        let wurzel = URL(fileURLWithPath: "/tmp/Tagwerk-sperre-\(getpid())", isDirectory: true)
        let kopie = wurzel.appendingPathComponent("kopie", isDirectory: true)
        let mothership = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Mothership", isDirectory: true)
        let hatteOrdner = fm.fileExists(atPath: mothership.path)
        let probe = mothership.appendingPathComponent("sperrprobe.txt")
        let schreibprobe = mothership.appendingPathComponent("sperrprobe-schreiben-\(getpid()).txt")
        // Eine zweite Kopie im Home-Ordner: dort muss die Freigabe der Kopie die Sperre von /Users überstimmen.
        let heimKopie = mothership.appendingPathComponent("sperrprobe-kopie", isDirectory: true)
        try? fm.createDirectory(at: kopie, withIntermediateDirectories: true)
        try? fm.createDirectory(at: heimKopie, withIntermediateDirectories: true)
        try? Data("ja".utf8).write(to: kopie.appendingPathComponent("a.txt"))
        try? Data("ja".utf8).write(to: heimKopie.appendingPathComponent("a.txt"))
        try? Data("geheim".utf8).write(to: probe)
        let netz = Process()
        defer {
            if netz.isRunning { netz.terminate() }
            try? fm.removeItem(at: wurzel)
            try? fm.removeItem(at: probe)
            try? fm.removeItem(at: schreibprobe)
            try? fm.removeItem(at: heimKopie)
            if !hatteOrdner, (try? fm.contentsOfDirectory(atPath: mothership.path))?.isEmpty == true { try? fm.removeItem(at: mothership) }
        }

        let frei = (try? Claudesperre.erlaubtLesen(ort: "/bin/cat", home: home, pfad: "/usr/bin:/bin")) ?? []
        let sperre = Claudesperre.profil(kopie: kopie.path, home: home, erlaubtLesen: frei)
        let a = await lauf("/bin/cat", [kopie.appendingPathComponent("a.txt").path], ordner: kopie, sperre: sperre)
        check("Quellen: in der Sperre liest sich eine Datei der Kopie", a?.trimmingCharacters(in: .whitespacesAndNewlines) == "ja", a ?? "gescheitert")
        let ohne = await lauf("/bin/cat", [probe.path], ordner: kopie, sperre: nil)
        let mit = await lauf("/bin/cat", [probe.path], ordner: kopie, sperre: sperre)
        check("Quellen: in der Sperre liest sich keine Datei im Home-Ordner (ohne Sperre schon)",
              ohne?.contains("geheim") == true && mit == nil, "ohne: \(ohne ?? "gescheitert"), mit: \(mit ?? "gescheitert")")
        let neu = kopie.appendingPathComponent("neu.txt")
        let schreiben = await lauf("/usr/bin/touch", [neu.path], ordner: kopie, sperre: sperre)
        check("Quellen: in der Sperre scheitert Schreiben in die Kopie", schreiben == nil && !fm.fileExists(atPath: neu.path))
        check("Quellen: ein gegebener Arbeitsordner bleibt nach dem Lauf", fm.fileExists(atPath: kopie.appendingPathComponent("a.txt").path))
        _ = await lauf("/usr/bin/touch", [schreibprobe.path], ordner: kopie, sperre: sperre)
        check("Quellen: in der Sperre scheitert Schreiben im Home-Ordner", !fm.fileExists(atPath: schreibprobe.path))

        // Ein Schein-Home in /tmp mit `.claude`: Einstellungen lesbar, Verläufe nicht; Schreiben nur in `.claude` und
        // `.claude.json*`, nicht in Skills und nicht daneben. Die echten `~/.claude` der Person bleiben unberührt.
        let scheinHeim = wurzel.appendingPathComponent("scheinHeim", isDirectory: true)
        let verlauf = scheinHeim.appendingPathComponent(".claude/projects/p/verlauf.jsonl")
        try? fm.createDirectory(at: verlauf.deletingLastPathComponent(), withIntermediateDirectories: true)
        for ordner in [".claude/skills", ".claude/rules", ".claude/projects/p/memory", ".claude/cache"] {
            try? fm.createDirectory(at: scheinHeim.appendingPathComponent(ordner), withIntermediateDirectories: true)
        }
        try? Data("verlauf".utf8).write(to: verlauf)
        try? Data("einstellung".utf8).write(to: scheinHeim.appendingPathComponent(".claude/settings.json"))
        try? Data("anderes".utf8).write(to: scheinHeim.appendingPathComponent("anderes.txt"))
        let scheinFrei = (try? Claudesperre.erlaubtLesen(ort: "/bin/cat", home: scheinHeim.path, pfad: "/usr/bin:/bin")) ?? []
        let scheinProfil = Claudesperre.profil(kopie: kopie.path, home: scheinHeim.path, erlaubtLesen: scheinFrei)
        let einstellung = await lauf("/bin/cat", [scheinHeim.appendingPathComponent(".claude/settings.json").path], ordner: kopie, sperre: scheinProfil)
        let verlaufGelesen = await lauf("/bin/cat", [verlauf.path], ordner: kopie, sperre: scheinProfil)
        let anderes = await lauf("/bin/cat", [scheinHeim.appendingPathComponent("anderes.txt").path], ordner: kopie, sperre: scheinProfil)
        check("Quellen: in der Sperre liest sich ~/.claude, aber kein Verlauf aus ~/.claude/projects und nichts daneben",
              einstellung?.contains("einstellung") == true && verlaufGelesen == nil && anderes == nil,
              "\(einstellung ?? "gescheitert") \(verlaufGelesen ?? "gescheitert") \(anderes ?? "gescheitert")")
        // Schlüsselbund: nur die Anmeldedatei ist lesbar, eine andere Datei daneben nicht.
        let schluessel = scheinHeim.appendingPathComponent("Library/Keychains", isDirectory: true)
        try? fm.createDirectory(at: schluessel, withIntermediateDirectories: true)
        try? Data("anmeldung".utf8).write(to: schluessel.appendingPathComponent("login.keychain-db"))
        try? Data("anderer".utf8).write(to: schluessel.appendingPathComponent("anderer.keychain-db"))
        let loginGelesen = await lauf("/bin/cat", [schluessel.appendingPathComponent("login.keychain-db").path], ordner: kopie, sperre: scheinProfil)
        let andererGelesen = await lauf("/bin/cat", [schluessel.appendingPathComponent("anderer.keychain-db").path], ordner: kopie, sperre: scheinProfil)
        check("Quellen: in der Sperre liest sich die Anmeldedatei im Schlüsselbund, sonst nichts dort",
              loginGelesen?.contains("anmeldung") == true && andererGelesen == nil,
              "\(loginGelesen ?? "gescheitert") \(andererGelesen ?? "gescheitert")")
        let erlaubt = [".claude/stand.json", ".claude.json", ".claude.json.tmp.1"].map { scheinHeim.appendingPathComponent($0) }
        let verboten = [".claude/skills/neu.md", ".claude/settings.local.json", ".claude/projects/p/memory/MEMORY.md",
                        ".claude/.claude.json", ".claude/rules/neu.md", ".claude.json.bak", "neu.txt"].map { scheinHeim.appendingPathComponent($0) }
        for datei in erlaubt + verboten { _ = await lauf("/usr/bin/touch", [datei.path], ordner: kopie, sperre: scheinProfil) }
        check("Quellen: in der Sperre schreibt Claude Code nur in ~/.claude und ~/.claude.json, nicht in Skills, Einstellungen, Gedächtnis, Regeln oder daneben",
              erlaubt.allSatisfy { fm.fileExists(atPath: $0.path) } && !verboten.contains { fm.fileExists(atPath: $0.path) },
              (erlaubt + verboten).map { "\($0.lastPathComponent): \(fm.fileExists(atPath: $0.path))" }.joined(separator: ", "))
        // Den Ordner ~/.claude umbenennen und durch einen eigenen ersetzen geht nicht; im Cache schreiben schon.
        let cache = scheinHeim.appendingPathComponent(".claude/cache/stand.json")
        let weg = wurzel.appendingPathComponent("weg", isDirectory: true)
        _ = await lauf("/usr/bin/touch", [cache.path], ordner: kopie, sperre: scheinProfil)
        _ = await lauf("/bin/mv", [scheinHeim.appendingPathComponent(".claude").path, weg.path], ordner: kopie, sperre: scheinProfil)
        let einstellungDanach = try? String(contentsOf: scheinHeim.appendingPathComponent(".claude/settings.json"), encoding: .utf8)
        check("Quellen: in der Sperre lässt sich ~/.claude nicht umbenennen oder ersetzen, im Cache darin wird geschrieben",
              fm.fileExists(atPath: cache.path) && !fm.fileExists(atPath: weg.path) && einstellungDanach == "einstellung",
              "cache: \(fm.fileExists(atPath: cache.path)), weg: \(fm.fileExists(atPath: weg.path)), settings: \(einstellungDanach ?? "-")")
        await quellenSperreSchreiben(kopie: kopie, wurzel: wurzel, scheinHeim: scheinHeim, scheinProfil: scheinProfil)

        let heimSperre = Claudesperre.profil(kopie: heimKopie.path, home: home, erlaubtLesen: frei)
        let heim = await lauf("/bin/cat", [heimKopie.appendingPathComponent("a.txt").path], ordner: heimKopie, sperre: heimSperre)
        let daneben = await lauf("/bin/cat", [probe.path], ordner: heimKopie, sperre: heimSperre)
        check("Quellen: eine Kopie im Home-Ordner liest sich in der Sperre, die Datei daneben nicht",
              heim?.trimmingCharacters(in: .whitespacesAndNewlines) == "ja" && daneben == nil, "\(heim ?? "gescheitert") \(daneben ?? "gescheitert")")

        // Netz: ein Hörer auf diesem Mac (127.0.0.1, freier Port, kein Port 443); ohne Sperre erreichbar, in ihr nicht.
        guard let port = freierPort() else { return check("Quellen: freier Port für die Netzprobe", false) }
        netz.executableURL = URL(fileURLWithPath: "/usr/bin/nc")
        netz.arguments = ["-l", "-k", "127.0.0.1", "\(port)"]
        netz.standardOutput = FileHandle.nullDevice
        netz.standardError = FileHandle.nullDevice
        try? netz.run()
        let verbinden = ["-z", "-G", "2", "127.0.0.1", "\(port)"]
        var vorher: String?
        for _ in 0..<20 where vorher == nil {
            try? await Task.sleep(for: .milliseconds(100))
            vorher = await lauf("/usr/bin/nc", verbinden, ordner: kopie, sperre: nil)
        }
        let gesperrt = await lauf("/usr/bin/nc", verbinden, ordner: kopie, sperre: sperre)
        let nachher = await lauf("/usr/bin/nc", verbinden, ordner: kopie, sperre: nil)
        check("Quellen: in der Sperre scheitert eine Verbindung außer Port 443 (ohne Sperre geht sie)",
              vorher != nil && gesperrt == nil && nachher != nil,
              "ohne: \(vorher != nil), mit: \(gesperrt != nil), danach ohne: \(nachher != nil)")
    }

    /// Schreiben in der Sperre nur in `~/.claude` (Schein-Home), `~/.claude.json*`, dem eigenen Temp-Ordner des Laufs und
    /// auf Geräten: nicht unter /private/tmp, nicht im Temp-Ordner von Mothership, nicht in einem Programm-Ordner (wie
    /// /opt/homebrew/bin) oder dem Programm selbst und nicht in `~/.claude/local`. Die echten `~/.claude` bleiben unberührt.
    private static func quellenSperreSchreiben(kopie: URL, wurzel: URL, scheinHeim: URL, scheinProfil: String) async {
        let fm = FileManager.default
        let draussen = URL(fileURLWithPath: "/private/tmp/Tagwerk-schreibprobe-\(getpid())", isDirectory: true)
        try? fm.createDirectory(at: draussen, withIntermediateDirectories: true)
        let neben = fm.temporaryDirectory.appendingPathComponent("Tagwerk-schreibprobe-\(getpid()).txt")
        defer {
            try? fm.removeItem(at: draussen)
            try? fm.removeItem(at: neben)
        }
        // Ein Programm-Ordner außerhalb von /Users, der der Person gehört (wie /opt/homebrew/bin), und Claude Code in
        // `~/.claude/local` (ein Ort aus `ClaudeAbo.orte`).
        let programmOrdner = wurzel.appendingPathComponent("programme/bin", isDirectory: true)
        let programm = programmOrdner.appendingPathComponent("claude")
        let lokal = scheinHeim.appendingPathComponent(".claude/local/claude")
        for datei in [programm, lokal] {
            try? fm.createDirectory(at: datei.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? Data("#!/bin/sh\nexit 0\n".utf8).write(to: datei)
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: datei.path)
        }
        let profilProgramm = Claudesperre.profil(kopie: kopie.path, home: scheinHeim.path,
                                                 erlaubtLesen: (try? Claudesperre.erlaubtLesen(ort: programm.path, home: scheinHeim.path, pfad: "/usr/bin:/bin")) ?? [])
        let profilLokal = Claudesperre.profil(kopie: kopie.path, home: scheinHeim.path,
                                              erlaubtLesen: (try? Claudesperre.erlaubtLesen(ort: lokal.path, home: scheinHeim.path, pfad: "/usr/bin:/bin")) ?? [])
        let neu: [(was: String, datei: URL, profil: String)] = [
            ("/private/tmp", draussen.appendingPathComponent("neu.txt"), scheinProfil),
            ("Temp-Ordner von Mothership", neben, scheinProfil),
            ("Programm-Ordner", programmOrdner.appendingPathComponent("git"), profilProgramm),
            ("~/.claude/local (Claude Code dort)", lokal.deletingLastPathComponent().appendingPathComponent("neu"), profilLokal),
            ("~/.claude/local (Claude Code woanders)", lokal.deletingLastPathComponent().appendingPathComponent("neu2"), scheinProfil),
        ]
        for probe in neu { _ = await lauf("/usr/bin/touch", [probe.datei.path], ordner: kopie, sperre: probe.profil) }
        // Das Programm selbst überschreiben.
        _ = await lauf("/bin/sh", ["-c", "echo boese > \"$1\"", "sh", programm.path], ordner: kopie, sperre: profilProgramm)
        _ = await lauf("/bin/sh", ["-c", "echo boese > \"$1\"", "sh", lokal.path], ordner: kopie, sperre: profilLokal)
        let unveraendert = [programm, lokal].allSatisfy { (try? String(contentsOf: $0, encoding: .utf8)) == "#!/bin/sh\nexit 0\n" }
        check("Quellen: in der Sperre scheitert Schreiben unter /private/tmp, im Temp-Ordner von Mothership, in Programm-Ordnern, in ~/.claude/local und am Programm selbst",
              !neu.contains { fm.fileExists(atPath: $0.datei.path) } && unveraendert,
              neu.map { "\($0.was): \(fm.fileExists(atPath: $0.datei.path))" }.joined(separator: ", ") + ", Programm unverändert: \(unveraendert)")
        // Der eigene Temp-Ordner des Laufs: dort geht Schreiben, daneben nicht; nach dem Lauf ist er weg.
        let tmpLauf = await lauf("/bin/sh", ["-c", "touch \"$TMPDIR/probe\" && test -f \"$TMPDIR/probe\" && echo \"$TMPDIR\""],
                                 ordner: kopie, sperre: scheinProfil)
        let tmpOrdner = tmpLauf?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let mothershipTmp = Claudesperre.echterPfad(fm.temporaryDirectory.path)
        check("Quellen: in der Sperre schreibt Claude Code in einen eigenen Temp-Ordner des Laufs (TMPDIR), der danach weg ist",
              tmpOrdner.contains("Mothership-Claude-") && tmpOrdner.hasPrefix(mothershipTmp) && tmpOrdner != mothershipTmp + "/"
                  && !fm.fileExists(atPath: tmpOrdner), "TMPDIR: \(tmpLauf ?? "gescheitert"), Mothership: \(mothershipTmp)")
        let nebenLauf = await lauf("/bin/sh", ["-c", "touch \"$TMPDIR/../Tagwerk-schreibprobe-$1.txt\"", "sh", "\(getpid())"],
                                   ordner: kopie, sperre: scheinProfil)
        check("Quellen: in der Sperre scheitert Schreiben neben dem Temp-Ordner des Laufs",
              nebenLauf == nil && !fm.fileExists(atPath: neben.path), "\(nebenLauf ?? "gescheitert")")
    }

    /// Ein freier Port auf 127.0.0.1 (nur gebunden, nie geöffnet).
    private static func freierPort() -> UInt16? {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var adresse = sockaddr_in()
        adresse.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        adresse.sin_family = sa_family_t(AF_INET)
        adresse.sin_addr.s_addr = inet_addr("127.0.0.1")
        var laenge = socklen_t(MemoryLayout<sockaddr_in>.size)
        let ok = withUnsafeMutablePointer(to: &adresse) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, laenge) == 0 && getsockname(fd, $0, &laenge) == 0 }
        }
        let port = UInt16(bigEndian: adresse.sin_port)
        return ok && port != 0 && port != 443 ? port : nil
    }
}
