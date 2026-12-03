import Foundation

// S-086: ein Artikel aus dem Browser in den Eingang des Wikis (`raw/`). Mothership holt die Seite, nimmt den Haupttext
// ohne Menüs, Werbung und Fußzeile (wie die Lesedarstellung eines Browsers), schreibt ihn als Markdown mit Kopfkommentar
// und legt ihn in den Eingang. Bilder bleiben im Netz und werden nicht geladen.

public struct Artikel: Equatable, Sendable {
    public let titel: String
    public let markdown: String

    /// Was der Knopf in der Leiste des Browsers (oder ein anderer Weg) schickt.
    public struct Auftrag: Equatable, Sendable {
        public let adresse: URL
        public let auswahl: String?
        public let schluessel: String?
        public init(adresse: URL, auswahl: String?, schluessel: String?) {
            self.adresse = adresse
            self.auswahl = auswahl
            self.schluessel = schluessel
        }
    }

    /// Die Datei im Eingang: Pfad und Text.
    public struct Datei: Equatable, Sendable {
        public let pfad: String
        public let text: String
    }

    // MARK: Adresse

    /// Nur https und nie ein Rechner auf diesem Mac oder im eigenen Netz (Router, NAS): ein Lesezeichen auf einer fremden
    /// Seite darf Mothership nicht ins Heimnetz schicken. IP-Adressen gehen gar nicht (Artikel haben einen Namen).
    public static func darfHolen(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host() else { return false }
        return rechnerErlaubt(host)
    }

    /// Ein Rechner mit Namen im Internet: keine IP-Adresse, nichts auf diesem Mac oder im eigenen Netz.
    public static func rechnerErlaubt(_ rechner: String) -> Bool {
        var rein = rechner.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        // „fritz.box.“ (mit Punkt am Ende) ist derselbe Rechner wie „fritz.box“.
        while rein.hasSuffix(".") { rein.removeLast() }
        guard rein.contains("."), !rein.contains(":"), !rein.contains("..") else { return false }
        // IP-Adressen in jeder Schreibweise: 192.168.1.1, 0177.0.0.1, 0x7f.0.0.1.
        let teile = rein.split(separator: ".")
        if teile.contains(where: { $0.hasPrefix("0x") }) || teile.allSatisfy({ $0.allSatisfy(\.isNumber) }) { return false }
        let lokal = [".local", ".lan", ".home", ".box", ".internal", ".localhost", ".arpa", ".intranet", ".corp", ".localdomain"]
        return !lokal.contains { rein.hasSuffix($0) } && rein != "localhost"
    }

    /// Wohin eine neue Quelle geschrieben werden darf: eine neue Markdown-Datei direkt in `raw/` (nie überschreiben,
    /// sonst nichts unter `raw/`, `Wikischutz`).
    public static func neueQuelleErlaubt(_ pfad: String) -> Bool {
        let teile = pfad.split(separator: "/", omittingEmptySubsequences: false)
        return teile.count == 2 && teile[0] == "raw" && pfad.hasSuffix(".md") && !teile[1].hasPrefix(".")
            && !teile[1].contains("..") && !teile[1].isEmpty
    }

    /// `mothership://eingang?adresse=…&auswahl=…&schluessel=…`; nil für alles andere und für Adressen ohne https.
    public static func auftrag(aus url: URL) -> Auftrag? {
        guard url.scheme?.lowercased() == "mothership", url.host()?.lowercased() == "eingang",
              let teile = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              let text = teile.first(where: { $0.name == "adresse" })?.value, let adresse = URL(string: text),
              adresse.scheme?.lowercased() == "https" else { return nil }
        // Höchstens so viel wie das Lesezeichen schickt; mehr kommt nur von einer fremden Seite.
        let auswahl = teile.first { $0.name == "auswahl" }?.value.map { String($0.prefix(auswahlGrenze)) }?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return Auftrag(adresse: adresse, auswahl: auswahl?.isEmpty == false ? auswahl : nil,
                       schluessel: teile.first { $0.name == "schluessel" }?.value)
    }

    /// Das Lesezeichen für die Leiste des Browsers: schickt Adresse und markierte Stelle an Mothership, mit dem Schlüssel,
    /// an dem Mothership erkennt, dass es die Person war (eine fremde Seite kennt ihn nicht).
    /// So viele Zeichen einer markierten Stelle nimmt Mothership höchstens.
    public static let auswahlGrenze = 4000

    public static func lesezeichen(schluessel: String) -> String {
        "javascript:(function(){location.href='mothership://eingang?adresse='+encodeURIComponent(location.href)"
            + "+'&auswahl='+encodeURIComponent(Array.from(String(window.getSelection())).slice(0,4000).join(''))+'&schluessel=\(schluessel)';})();"
    }

    // MARK: Datei

    /// Die Datei für den Eingang: Name aus dem Titel (sonst aus dem Rechner), nie eine vorhandene überschreiben;
    /// oben der Kopfkommentar wie bei den vorhandenen Rohdateien, darunter die markierte Stelle als Zitat.
    public static func datei(titel: String, markdown: String, adresse: URL, auswahl: String?, datum: String,
                             vorhanden: [String]) -> Datei {
        let vergeben = Set(vorhanden.filter { $0.lowercased().hasPrefix("raw/") }.map {
            (($0 as NSString).lastPathComponent as NSString).deletingPathExtension.lowercased()
        })
        let grundlage = titel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? (adresse.host() ?? "artikel") : titel
        let name = Wikiname.aus(grundlage, vergeben: vergeben)
        var text = "<!-- Abgerufen \(datum) von \(adresse.absoluteString.replacingOccurrences(of: "--", with: "%2D%2D")) -->\n"
        if let auswahl = auswahl?.trimmingCharacters(in: .whitespacesAndNewlines), !auswahl.isEmpty {
            text += auswahl.components(separatedBy: .newlines).map { "> " + $0 }.joined(separator: "\n") + "\n\n"
        }
        text += markdown.trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
        return Datei(pfad: "raw/\(name).md", text: text)
    }

    // MARK: Haupttext

    /// Liest eine Seite: Titel und Haupttext als Markdown; nil, wenn sie sich nicht lesen lässt oder keinen Text hat.
    public static func lesen(html: String, adresse: URL) -> Artikel? {
        guard let dokument = try? XMLDocument(xmlString: html5Umschreiben(html), options: [.documentTidyHTML, .nodeLoadExternalEntitiesNever]),
              let wurzel = dokument.rootElement() else { return nil }
        let seitentitel = (try? wurzel.nodes(forXPath: "//head/title").first?.stringValue) ?? nil
        guard let body = (try? wurzel.nodes(forXPath: "//body").first as? XMLElement) ?? nil else { return nil }
        wegraeumen(body)
        let haupt = hauptteil(body)
        let leser = Leser(basis: adresse)
        let markdown = leser.bloecke(haupt).joined(separator: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !markdown.isEmpty else { return nil }
        let ueberschrift = ((try? haupt.nodes(forXPath: ".//h1").first?.stringValue) ?? nil).map(Leser.einfach)
        let titel = ueberschrift.flatMap { $0.isEmpty ? nil : $0 } ?? kuerzen(seitentitel ?? "")
        return Artikel(titel: titel, markdown: markdown)
    }

    /// Die HTML-Reparatur des Mac kennt die Elemente von HTML5 nicht und wirft sie weg (mit ihnen die Grenze zwischen
    /// Menü und Artikel). Darum werden sie vorher zu `div` mit ihrem Namen in `data-tag`; `Artikel.name` liest ihn zurück.
    static let html5Tags = ["article", "main", "nav", "header", "footer", "aside", "section", "figure", "figcaption",
                            "template", "dialog", "picture", "video", "audio", "details", "summary", "svg", "time", "mark"]
    static let html5Muster = try! NSRegularExpression(pattern: "<(/?)(" + html5Tags.joined(separator: "|") + ")(?=[\\s>/])",
                                                      options: [.caseInsensitive])

    static func html5Umschreiben(_ html: String) -> String {
        let ganz = NSRange(html.startIndex..., in: html)
        var ergebnis = ""
        var stelle = html.startIndex
        for treffer in html5Muster.matches(in: html, range: ganz) {
            guard let r = Range(treffer.range, in: html), let schluss = Range(treffer.range(at: 1), in: html),
                  let name = Range(treffer.range(at: 2), in: html) else { continue }
            ergebnis += html[stelle..<r.lowerBound]
            ergebnis += html[schluss].isEmpty ? "<div data-tag=\"\(html[name].lowercased())\"" : "</div"
            stelle = r.upperBound
        }
        return ergebnis + html[stelle...]
    }

    /// Der Name eines Elements, auch eines umgeschriebenen HTML5-Elements.
    static func name(_ e: XMLElement) -> String {
        e.attribute(forName: "data-tag")?.stringValue ?? e.name?.lowercased() ?? ""
    }

    /// „Glasfaser im Haus – Technikblog“ → „Glasfaser im Haus“.
    static func kuerzen(_ titel: String) -> String {
        let t = Leser.einfach(titel)
        for trenner in [" – ", " — ", " | ", " - ", " · "] {
            if let r = t.range(of: trenner, options: .backwards) { return String(t[..<r.lowerBound]) }
        }
        return t
    }

    /// Was nie zum Artikel gehört.
    static let wegTags: Set<String> = ["script", "style", "noscript", "nav", "header", "footer", "aside", "form", "iframe",
                                       "svg", "button", "input", "select", "textarea", "template", "dialog", "figure", "img",
                                       "picture", "video", "audio", "canvas", "object", "embed", "link", "meta"]
    /// Klassen und Kennungen von Kästen um den Artikel herum (ganze Wörter, „header“ ist nicht „head“).
    static let wegWoerter: Set<String> = ["ad", "ads", "advert", "advertisement", "werbung", "anzeige", "cookie", "cookies",
                                          "banner", "newsletter", "share", "social", "comments", "comment", "related",
                                          "sidebar", "menu", "nav", "navigation", "footer", "promo", "popup", "modal", "breadcrumb"]

    static func wegraeumen(_ element: XMLElement) {
        for kind in element.children ?? [] {
            guard let e = kind as? XMLElement else {
                if kind.kind == .comment { kind.detach() }
                continue
            }
            let name = Artikel.name(e)
            let merkmale = [e.attribute(forName: "class")?.stringValue, e.attribute(forName: "id")?.stringValue,
                            e.attribute(forName: "role")?.stringValue]
                .compactMap { $0?.lowercased() }
                .flatMap { $0.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init) }
            let versteckt = e.attribute(forName: "hidden") != nil || e.attribute(forName: "aria-hidden")?.stringValue == "true"
            if wegTags.contains(name) || versteckt || merkmale.contains(where: wegWoerter.contains) {
                e.detach()
            } else {
                wegraeumen(e)
            }
        }
    }

    /// Der Hauptteil: `article` oder `main`, sonst der Kasten, in dessen Absätzen der meiste Text steht.
    static func hauptteil(_ body: XMLElement) -> XMLElement {
        for pfad in [".//*[@data-tag='article']", ".//*[@data-tag='main']", ".//*[@role='main']"] {
            if let treffer = ((try? body.nodes(forXPath: pfad)) ?? []).compactMap({ $0 as? XMLElement })
                .max(by: { ($0.stringValue ?? "").count < ($1.stringValue ?? "").count }),
               (treffer.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines).count > 80 {
                return treffer
            }
        }
        var punkte: [ObjectIdentifier: (XMLElement, Int)] = [:]
        for case let p as XMLElement in (try? body.nodes(forXPath: ".//p | .//li | .//pre")) ?? [] {
            guard let eltern = p.parent as? XMLElement else { continue }
            let laenge = Leser.einfach(p.stringValue ?? "").count
            punkte[ObjectIdentifier(eltern), default: (eltern, 0)].1 += laenge
        }
        return punkte.values.max(by: { $0.1 < $1.1 })?.0 ?? body
    }
}

/// Wandelt den Hauptteil in Markdown: Überschriften, Absätze, Listen, Zitate, Code, Links mit voller Adresse.
struct Leser {
    let basis: URL

    static func einfach(_ text: String) -> String {
        text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    static let blockTags: Set<String> = ["p", "div", "section", "article", "main", "h1", "h2", "h3", "h4", "h5", "h6", "ul", "ol",
                                         "li", "blockquote", "pre", "table", "tr", "hr", "dl", "dt", "dd", "figcaption", "details", "summary"]

    func bloecke(_ element: XMLElement) -> [String] {
        var ergebnis: [String] = []
        var zeile = ""
        func absatzEnde() {
            let t = zeile.trimmingCharacters(in: .whitespaces)
            if !t.isEmpty { ergebnis.append(t) }
            zeile = ""
        }
        for kind in element.children ?? [] {
            guard let e = kind as? XMLElement, case let name = Artikel.name(e), Self.blockTags.contains(name) else {
                zeile += inline(kind)
                continue
            }
            absatzEnde()
            ergebnis.append(contentsOf: block(e, name: name))
        }
        absatzEnde()
        return ergebnis.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    func block(_ e: XMLElement, name: String) -> [String] {
        switch name {
        case "h1", "h2", "h3", "h4", "h5", "h6":
            let text = Self.einfach(inlineKinder(e))
            return text.isEmpty ? [] : [String(repeating: "#", count: Int(name.dropFirst()) ?? 1) + " " + text]
        case "p", "dt", "dd", "figcaption", "summary":
            return [Self.einfach(inlineKinder(e))]
        case "ul", "ol":
            return [liste(e, nummeriert: name == "ol", tiefe: 0)]
        case "blockquote":
            let innen = bloecke(e).joined(separator: "\n\n")
            return [innen.components(separatedBy: "\n").map { $0.isEmpty ? ">" : "> " + $0 }.joined(separator: "\n")]
        case "pre":
            let code = (e.stringValue ?? "").trimmingCharacters(in: .newlines)
            return code.isEmpty ? [] : ["```\n" + code + "\n```"]
        case "hr":
            return ["---"]
        case "table":
            return [tabelle(e)]
        default:
            return bloecke(e)
        }
    }

    func liste(_ e: XMLElement, nummeriert: Bool, tiefe: Int) -> String {
        var zeilen: [String] = []
        var nummer = 1
        for case let li as XMLElement in e.children ?? [] where Artikel.name(li) == "li" {
            let einzug = String(repeating: "  ", count: tiefe)
            var text = ""
            var unter: [String] = []
            for kind in li.children ?? [] {
                if let k = kind as? XMLElement, case let n = Artikel.name(k), n == "ul" || n == "ol" {
                    unter.append(liste(k, nummeriert: n == "ol", tiefe: tiefe + 1))
                } else if let k = kind as? XMLElement, case let n = Artikel.name(k), Self.blockTags.contains(n) {
                    text += " " + block(k, name: n).joined(separator: " ")
                } else {
                    text += inline(kind)
                }
            }
            zeilen.append(einzug + (nummeriert ? "\(nummer). " : "- ") + Self.einfach(text))
            zeilen.append(contentsOf: unter)
            nummer += 1
        }
        return zeilen.joined(separator: "\n")
    }

    func tabelle(_ e: XMLElement) -> String {
        let reihen = ((try? e.nodes(forXPath: ".//tr")) ?? []).compactMap { $0 as? XMLElement }.map { tr in
            (tr.children ?? []).compactMap { $0 as? XMLElement }.filter { ["td", "th"].contains($0.name?.lowercased() ?? "") }
                .map { Self.einfach(inlineKinder($0)).replacingOccurrences(of: "|", with: "\\|") }
        }.filter { !$0.isEmpty }
        guard let kopf = reihen.first else { return "" }
        var zeilen = ["| " + kopf.joined(separator: " | ") + " |", "|" + kopf.map { _ in " --- |" }.joined()]
        zeilen += reihen.dropFirst().map { "| " + $0.joined(separator: " | ") + " |" }
        return zeilen.joined(separator: "\n")
    }

    func inlineKinder(_ e: XMLElement) -> String {
        (e.children ?? []).map(inline).joined()
    }

    func inline(_ knoten: XMLNode) -> String {
        guard let e = knoten as? XMLElement else {
            guard knoten.kind == .text else { return "" }
            // Leerraum zusammenfassen, aber an den Rändern erhalten (zwischen zwei Wörtern verschiedener Knoten).
            let roh = knoten.stringValue ?? ""
            var t = Self.einfach(roh)
            if let erstes = roh.first, erstes.isWhitespace { t = " " + t }
            if let letztes = roh.last, letztes.isWhitespace, !t.hasSuffix(" ") { t += " " }
            return t
        }
        let innen = inlineKinder(e)
        let kern = innen.trimmingCharacters(in: .whitespaces)
        func umrahmen(_ zeichen: String) -> String {
            guard !kern.isEmpty else { return innen }
            let vorn = innen.hasPrefix(" ") ? " " : "", hinten = innen.hasSuffix(" ") ? " " : ""
            return vorn + zeichen + kern + zeichen + hinten
        }
        switch Artikel.name(e) {
        case "strong", "b": return umrahmen("**")
        case "em", "i": return umrahmen("*")
        case "code", "kbd", "samp": return umrahmen("`")
        case "br": return "\n"
        case "a":
            guard !kern.isEmpty, let href = e.attribute(forName: "href")?.stringValue,
                  let ziel = URL(string: href, relativeTo: basis)?.absoluteURL,
                  ["https", "http", "mailto"].contains(ziel.scheme?.lowercased() ?? "") else { return innen }
            let vorn = innen.hasPrefix(" ") ? " " : "", hinten = innen.hasSuffix(" ") ? " " : ""
            return vorn + "[\(kern)](\(ziel.absoluteString))" + hinten
        default:
            return innen
        }
    }
}
