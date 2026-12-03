import AppKit
import TagwerkKit

/// Feintuning 20: der Abschnitt KI. Das Testcenter stellt die sechs Aufgaben, bewertet ohne KI, merkt sich das Ergebnis
/// und lässt sich abbrechen; ohne KI oder ohne Auswahl läuft nichts.
extension SelfTest {
    static func testcenter(model: AppModel) async {
        let tc = model.testcenter
        let ki = model.agentenTestKI
        let alteDauer = ki.dauer, alteAntwort = ki.antwort
        defer { ki.antwortGeber = nil; ki.dauer = alteDauer; ki.antwort = alteAntwort }
        for e in tc.ergebnisse { tc.vergessen(e.modellID) }

        model.sidebar = .ki
        check("Feintuning 20 die KI-Übersicht ist eine Seite", model.sidebar == .ki)
        model.sidebar = .testcenter
        guard let modell = TestcenterModell.pruefbar(model.ki.verwaltung).first else {
            return check("Feintuning 20 es gibt ein Modell zum Prüfen", false)
        }
        check("Feintuning 20 die Spracherkennung ist kein Prüfling",
              !TestcenterModell.pruefbar(model.ki.verwaltung).contains { $0.id == Modelleintrag.appleSprache.id })

        // Ohne Auswahl und ohne KI läuft nichts.
        tc.auswahl = []
        model.testlaufStarten()
        check("Feintuning 20 ohne Auswahl startet kein Testlauf", !tc.laeuftGerade && model.hinweis == "Wähle zuerst die Modelle.")
        tc.auswahl = [modell.id]
        model.ki.einstellungen.an = false
        model.testlaufStarten()
        check("Feintuning 20 mit ausgeschalteter KI startet kein Testlauf", !tc.laeuftGerade && model.hinweis?.contains("ausgeschaltet") == true)
        model.ki.einstellungen.an = true
        model.hinweis = nil

        // Ein Modell, das alles richtig beantwortet (bis aufs Übersetzen).
        ki.dauer = .milliseconds(2)
        ki.antwortGeber = { frage in
            if frage.contains("17 mal 23") { return "391" }
            if frage.contains("genau einem Wort") { return "Blau." }
            if frage.contains("Fasse") { return "Herr Meier will das Angebot für das Lager bis Freitag, unter 40 000 Euro." }
            if frage.contains("Zahnarzt") { return #"{"titel": "Zahnarzt", "monat": 3, "tag": 12, "uhrzeit": "09:30"}"# }
            if frage.contains("Werkzeuge") { return #"{"werkzeug": "wetter", "argumente": {"ort": "Hamburg"}}"# }
            if frage.contains("HTML-Seite") { return Self.beispielSeite }
            if frage.contains("Labyrinth-Spiel") { return Self.beispielSpiel }
            return "Le chien dort."
        }
        model.testlaufStarten()
        check("Feintuning 20 der Testlauf läuft und steht im Menü", tc.laeuftGerade && MenuState.shared.testlaufLaeuft, "\(model.hinweis ?? "-") an=\(model.ki.einstellungen.an) \(tc.auswahl)")
        await lange { !tc.laeuftGerade }
        let e = tc.ergebnis(modell.id)
        check("Feintuning 20 und 22 sieben von acht bestanden, ohne KI bewertet, Webseite und Spiel dabei",
              e?.bestanden == 7 && e?.schwaechen == [.uebersetzen] && e?.einzeln.count == Pruefaufgabe.alle.count
                  && e?.ergebnis(.webseite)?.bestanden == true && e?.ergebnis(.spiel)?.bestanden == true,
              "\(e?.einzeln.mapValues(\.bestanden) ?? [:])")
        check("Feintuning 20 jede Aufgabe in einer frischen Sitzung mit ihrer Anweisung",
              ki.rahmen == Pruefaufgabe.alle.last?.anweisungen)
        check("Feintuning 20 das Urteil nennt die Stärken", e?.urteil.hasPrefix("Gut für Rechnen") == true, e?.urteil ?? "")
        check("Feintuning 20 nach dem Lauf ist das Modell gewählt und das Menü frei",
              tc.gewaehlt == modell.id && !MenuState.shared.testlaufLaeuft)

        // Feintuning 22: „Ansehen“ legt die Seite mit den echten Bildern in einen eigenen Ordner und zeigt das Blatt.
        if let spiel = Pruefaufgabe.alle.first(where: { $0.id == "spiel" }), let webseite = Pruefaufgabe.alle.first(where: { $0.id == "webseite" }) {
            tc.ansehen(modell.id, aufgabe: webseite)
            let seite = tc.vorschau?.seite
            let bilder = seite.map { (try? FileManager.default.contentsOfDirectory(atPath: $0.deletingLastPathComponent().appending(path: "bilder").path)) ?? [] } ?? []
            check("Feintuning 22 Ansehen legt die Seite mit den vier Bildern der App an und zeigt sie",
                  seite.map { FileManager.default.fileExists(atPath: $0.path) } == true && Set(bilder) == Set(Pruefaufgabe.bilder.map(\.datei))
                      && tc.vorschau?.titel.contains("Webseite bauen") == true,
                  "\(bilder)")
            check("Feintuning 22 die Seite im Ordner ist das HTML der Antwort, ohne Text drumherum",
                  seite.flatMap { try? String(contentsOf: $0, encoding: .utf8) } == tc.ergebnis(modell.id)?.einzeln["webseite"].flatMap { Testcenter.html($0.antwort) })
            await lange { NSApp.windows.contains { $0.isSheet && $0.isVisible } }
            check("Feintuning 22 die Vorschau steht als Blatt da", NSApp.windows.contains { $0.isSheet && $0.isVisible })
            tc.vorschau = nil
            await lange { !NSApp.windows.contains { $0.isSheet && $0.isVisible } }
            tc.ansehen(modell.id, aufgabe: spiel)
            check("Feintuning 22 auch das Spiel lässt sich öffnen", tc.vorschau?.titel.contains("Spiel programmieren") == true)
            tc.vorschau = nil
            await lange { !NSApp.windows.contains { $0.isSheet && $0.isVisible } }
        }
        check("Feintuning 22 eine Antwort ohne HTML gibt keine Vorschau",
              Programmvorschau.anlegen(antwort: "Ich kann leider keine Seite schreiben.", titel: "x") == nil)

        // Abbrechen: nichts Halbes bleibt stehen.
        tc.vergessen(modell.id)
        ki.dauer = .milliseconds(200)
        model.testlaufStarten()
        try? await Task.sleep(for: .milliseconds(100))
        tc.abbrechen()
        try? await Task.sleep(for: .milliseconds(400))
        check("Feintuning 20 Abbrechen hält den Lauf an, ohne halbes Ergebnis",
              !tc.laeuftGerade && tc.ergebnis(modell.id) == nil && !MenuState.shared.testlaufLaeuft)
        tc.vergessen(modell.id)
        check("Feintuning 20 Vergessen löscht das Ergebnis", tc.ergebnisse.isEmpty && tc.gewaehlt == nil)
        model.sidebar = .startseite
    }

    /// Feintuning 22: eine Seite, wie ein gutes Modell sie schreibt (auch für die Bilder des Testcenters).
    static let beispielSeite = #"""
    Hier ist die Seite:
    ```html
    <!DOCTYPE html>
    <html lang="de"><head><meta charset="utf-8"><title>Mothership</title>
    <style>
    body { margin: 0; font: 15px -apple-system, sans-serif; color: #1d1d1f; background: linear-gradient(160deg, #eef4fb, #f7f2fb); }
    header { text-align: center; padding: 40px 24px 16px; }
    h1 { font-size: 44px; margin: 8px 0; animation: auftauchen 1.2s ease-out both; }
    p.unter { color: #555; font-size: 18px; animation: auftauchen 1.2s .3s ease-out both; }
    @keyframes auftauchen { from { opacity: 0; transform: translateY(16px) } to { opacity: 1; transform: none } }
    @keyframes schweben { 0%, 100% { transform: translateY(0) } 50% { transform: translateY(-8px) } }
    .schiff { animation: schweben 3s ease-in-out infinite; }
    .bilder { display: grid; grid-template-columns: repeat(2, 1fr); gap: 16px; padding: 16px 32px 40px; }
    figure { margin: 0; background: white; border-radius: 12px; overflow: hidden; box-shadow: 0 6px 24px rgba(0,0,0,.1);
             animation: auftauchen 1s ease-out both; }
    figure img { width: 100%; display: block; }
    figcaption { padding: 8px 12px; color: #555; }
    </style></head>
    <body>
    <header>
    <svg class="schiff" width="120" height="70" viewBox="0 0 120 70"><defs><linearGradient id="g" x1="0" x2="0" y1="0" y2="1">
    <stop offset="0" stop-color="#5b8def"/><stop offset="1" stop-color="#2a4fb0"/></linearGradient></defs>
    <ellipse cx="60" cy="38" rx="56" ry="14" fill="url(#g)"/><path d="M34 34 Q60 0 86 34 Z" fill="#cfe0ff"/>
    <circle cx="36" cy="60" r="5" fill="#9fc0ff"/><circle cx="60" cy="62" r="6" fill="#9fc0ff"/><circle cx="84" cy="60" r="5" fill="#9fc0ff"/></svg>
    <h1>Mothership</h1>
    <p class="unter">Dein Arbeitstag in einem Fenster. Kalender, Aufgaben, Notizen, E-Mail, Wiki, Dateien und KI, ohne Cloud.</p>
    </header>
    <section class="bilder">
    <figure><img src="bilder/startseite.jpg" alt="Startseite"><figcaption>Die Startseite mit Terminen, Wetter und Chat</figcaption></figure>
    <figure style="animation-delay:.2s"><img src="bilder/kalender.jpg" alt="Kalender"><figcaption>Der Kalender in der Woche</figcaption></figure>
    <figure style="animation-delay:.4s"><img src="bilder/wiki.jpg" alt="Wiki"><figcaption>Dein Wiki, direkt aus dem Ordner</figcaption></figure>
    <figure style="animation-delay:.6s"><img src="bilder/dokumente.jpg" alt="Dokumente"><figcaption>PDFs markieren und unterschreiben</figcaption></figure>
    </section>
    </body></html>
    ```
    """#

    /// Feintuning 22: ein kleines Labyrinth-Spiel, wie ein gutes Modell es schreibt.
    static let beispielSpiel = #"""
    <!DOCTYPE html><html><head><meta charset="utf-8"><title>Kometenjagd</title>
    <style>body{margin:0;background:#0b1020;color:#e8ecff;font:16px -apple-system,sans-serif;text-align:center}canvas{margin-top:12px}</style>
    </head><body><div id="stand">Punkte 0 · Leben 3</div><canvas id="feld" width="420" height="420"></canvas><script>
    const karte=["###############","#......#......#","#.##.#.#.#.##.#","#.............#","#.##.#####.##.#","#....#...#....#",
    "####.#.#.#.####","#......#......#","#.##.#####.##.#","#.............#","#.##.#.#.#.##.#","#....#...#....#","#.##.......##.#",
    "#......#......#","###############"].map(z=>z.split(""));const g=28,f=document.getElementById("feld").getContext("2d");
    let spieler={x:1,y:1,dx:0,dy:0},jaeger=[{x:13,y:13},{x:13,y:1}],punkte=0,leben=3,takt=0;
    document.addEventListener("keydown",e=>{const r={ArrowUp:[0,-1],ArrowDown:[0,1],ArrowLeft:[-1,0],ArrowRight:[1,0]}[e.key];
    if(r){[spieler.dx,spieler.dy]=r;e.preventDefault()} if(e.key===" ")location.reload()});
    const frei=(x,y)=>karte[y]&&karte[y][x]!=="#";
    function schritt(){if(frei(spieler.x+spieler.dx,spieler.y+spieler.dy)){spieler.x+=spieler.dx;spieler.y+=spieler.dy}
    if(karte[spieler.y][spieler.x]==="."){karte[spieler.y][spieler.x]=" ";punkte+=10}
    for(const j of jaeger){const w=[[1,0],[-1,0],[0,1],[0,-1]].filter(([a,b])=>frei(j.x+a,j.y+b));
    w.sort((p,q)=>Math.hypot(j.x+p[0]-spieler.x,j.y+p[1]-spieler.y)-Math.hypot(j.x+q[0]-spieler.x,j.y+q[1]-spieler.y));
    const [a,b]=Math.random()<.7?w[0]:w[Math.floor(Math.random()*w.length)];j.x+=a;j.y+=b;
    if(j.x===spieler.x&&j.y===spieler.y){leben--;spieler={x:1,y:1,dx:0,dy:0}}}}
    function zeichnen(){f.fillStyle="#0b1020";f.fillRect(0,0,420,420);karte.forEach((z,y)=>z.forEach((c,x)=>{
    if(c==="#"){f.fillStyle="#2a4fb0";f.fillRect(x*g+2,y*g+2,g-4,g-4)}else if(c==="."){f.fillStyle="#ffd36b";f.beginPath();
    f.arc(x*g+g/2,y*g+g/2,3,0,7);f.fill()}}));f.fillStyle="#7ef0c0";f.beginPath();f.arc(spieler.x*g+g/2,spieler.y*g+g/2,10,0,7);f.fill();
    f.fillStyle="#ff6b8a";for(const j of jaeger){f.fillRect(j.x*g+6,j.y*g+6,g-12,g-12)}
    document.getElementById("stand").textContent=leben>0?`Punkte ${punkte} · Leben ${leben}`:`Vorbei: ${punkte} Punkte · Leertaste`}
    function runde(){if(leben>0&&++takt%9===0)schritt();zeichnen();requestAnimationFrame(runde)}runde();
    </script></body></html>
    """#
}
