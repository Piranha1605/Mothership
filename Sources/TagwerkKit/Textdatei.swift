import Foundation

/// Feintuning 13: eine Textdatei zum Bearbeiten in Mothership. Zeichensatz, Byte-Reihenfolge-Marke und Zeilenende
/// bleiben beim Sichern, wie sie waren.
public struct Textdatei: Equatable, Sendable {
    public var text: String
    public let kodierung: String.Encoding
    public let bom: Bool

    public enum Fehler: Error, Equatable {
        /// Keine Textdatei (Nullbytes) oder kein Zeichensatz passt.
        case keinText
        /// Ein Zeichen lässt sich im Zeichensatz der Datei nicht schreiben.
        case zeichensatz
    }

    /// Größer öffnet Mothership nicht im Editor (dann das Standardprogramm).
    public static let groesste = 10 * 1_024 * 1_024

    public init(text: String = "", kodierung: String.Encoding = .utf8, bom: Bool = false) {
        self.text = text
        self.kodierung = kodierung
        self.bom = bom
    }

    /// Liest `daten`: UTF-8 (mit oder ohne Marke), UTF-16 mit Marke, sonst Windows-1252. Nullbytes heißen: kein Text.
    public init(daten: Data) throws {
        if daten.starts(with: [0xEF, 0xBB, 0xBF]) {
            guard let t = String(data: daten.dropFirst(3), encoding: .utf8) else { throw Fehler.keinText }
            self.init(text: t, kodierung: .utf8, bom: true)
        } else if daten.starts(with: [0xFF, 0xFE]) || daten.starts(with: [0xFE, 0xFF]) {
            guard let t = String(data: daten, encoding: .utf16) else { throw Fehler.keinText }
            self.init(text: t, kodierung: .utf16, bom: true)
        } else if daten.prefix(8_192).contains(0) {
            throw Fehler.keinText
        } else if let t = String(data: daten, encoding: .utf8) {
            self.init(text: t)
        } else if let t = String(data: daten, encoding: .windowsCP1252) {
            self.init(text: t, kodierung: .windowsCP1252)
        } else {
            throw Fehler.keinText
        }
    }

    /// Die Bytes zum Sichern, im Zeichensatz der Datei.
    public func daten() throws -> Data {
        if kodierung == .utf16 {
            // String.data(using: .utf16) schreibt die Marke selbst.
            guard let d = text.data(using: .utf16, allowLossyConversion: false) else { throw Fehler.zeichensatz }
            return d
        }
        guard let d = text.data(using: kodierung, allowLossyConversion: false) else { throw Fehler.zeichensatz }
        return bom ? Data([0xEF, 0xBB, 0xBF]) + d : d
    }

    /// Der Name des Zeichensatzes für Menschen.
    public var zeichensatz: String {
        switch kodierung {
        case .utf16: "UTF-16"
        case .windowsCP1252: "Windows-1252"
        default: "UTF-8"
        }
    }

    public var zeilen: Int { text.isEmpty ? 0 : text.split(separator: "\n", omittingEmptySubsequences: false).count }
}

/// Feintuning 13: was Mothership mit einer Datei kann. Word und Excel bearbeitet sie nicht (die gehen über
/// „Öffnen mit“ an Pages, Numbers oder Office), exportiert sie aber als PDF oder HTML.
public enum Dokumentart: Equatable, Sendable {
    /// Markdown: Editor mit Vorschau.
    case markdown
    /// Text und Quelltext: Editor.
    case text
    /// Formatierter Text (RTF, Word, OpenDocument, HTML): nur Export.
    case formatiert
    /// Ein Bild: Export als PDF.
    case bild
    case pdf
    case anderes

    public static let markdownEndungen: Set<String> = ["md", "markdown", "mdown", "mkd"]
    public static let textEndungen: Set<String> = [
        "txt", "text", "log", "json", "xml", "yaml", "yml", "toml", "ini", "conf", "cfg", "env", "properties",
        "css", "js", "mjs", "ts", "tsx", "jsx", "swift", "py", "rb", "go", "rs", "c", "h", "m", "cpp", "hpp", "java", "kt",
        "sh", "zsh", "bash", "fish", "sql", "php", "pl", "lua", "r", "tex", "srt", "vtt", "gitignore",
    ]
    public static let formatiertEndungen: Set<String> = ["rtf", "rtfd", "doc", "docx", "odt", "html", "htm", "webarchive"]
    public static let bildEndungen: Set<String> = ["png", "jpg", "jpeg", "heic", "heif", "tif", "tiff", "gif", "bmp", "webp"]

    public init(endung: String) {
        let e = endung.lowercased()
        if Self.markdownEndungen.contains(e) { self = .markdown }
        else if Self.textEndungen.contains(e) { self = .text }
        else if Self.formatiertEndungen.contains(e) { self = .formatiert }
        else if Self.bildEndungen.contains(e) { self = .bild }
        else if e == "pdf" { self = .pdf }
        else { self = .anderes }
    }

    /// Öffnet in Mothership im Editor.
    public var bearbeitbar: Bool { self == .markdown || self == .text }
    public var alsPDF: Bool { self == .markdown || self == .text || self == .formatiert || self == .bild }
    public var alsHTML: Bool { self == .markdown || self == .text || self == .formatiert }
}

/// Feintuning 13: Text und Markdown als eigenständige HTML-Datei (eine Datei, schlichte Schrift, druckbar).
public enum Dokumentexport {
    public static func html(markdown: String, titel: String) -> String {
        rahmen(titel: titel, inhalt: Markdown.bloecke(markdown).map(block).joined(separator: "\n"))
    }

    public static func html(text: String, titel: String) -> String {
        rahmen(titel: titel, inhalt: "<pre>\(maskiert(text))</pre>")
    }

    static func rahmen(titel: String, inhalt: String) -> String {
        """
        <!DOCTYPE html>
        <html lang="\(Textsprache.englisch ? "en" : "de")">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>\(maskiert(titel))</title>
        <style>
        body { font: 16px/1.5 -apple-system, "Helvetica Neue", Helvetica, Arial, sans-serif; max-width: 46em; margin: 2em auto; padding: 0 1em; color: #1d1d1f; }
        h1, h2, h3, h4 { line-height: 1.25; } /* grid: ok */
        pre, code { font: 13px/1.45 ui-monospace, Menlo, monospace; }
        pre { background: #f5f5f7; padding: 0.75em 1em; border-radius: 6px; white-space: pre-wrap; }
        blockquote { margin: 0; padding-left: 1em; border-left: 3px solid #d2d2d7; color: #515154; }
        table { border-collapse: collapse; }
        th, td { border: 1px solid #d2d2d7; padding: 0.3em 0.6em; }
        ul.aufgaben { list-style: none; padding-left: 1.2em; }
        </style>
        </head>
        <body>
        \(inhalt)
        </body>
        </html>
        """
    }

    static func block(_ b: MarkdownBlock) -> String {
        switch b {
        case .ueberschrift(let ebene, let text):
            let e = min(max(ebene, 1), 6)
            return "<h\(e)>\(imSatz(text))</h\(e)>"
        case .absatz(let text):
            return "<p>\(imSatz(text).replacingOccurrences(of: "\n", with: "<br>\n"))</p>"
        case .liste(let geordnet, let punkte):
            let aufgaben = punkte.contains { $0.erledigt != nil }
            let tag = geordnet ? "ol" : "ul"
            let punkteHTML = punkte.map { p -> String in
                let haken = p.erledigt.map { $0 ? "☑ " : "☐ " } ?? ""
                let einzug = p.ebene > 0 ? " style=\"margin-left: \(p.ebene * 24)px\"" : ""
                return "<li\(einzug)>\(haken)\(imSatz(p.text))</li>"
            }.joined()
            return "<\(tag)\(aufgaben ? " class=\"aufgaben\"" : "")>\(punkteHTML)</\(tag)>"
        case .zitat(let text):
            return "<blockquote><p>\(imSatz(text).replacingOccurrences(of: "\n", with: "<br>\n"))</p></blockquote>"
        case .tabelle(let kopf, let ausrichtung, let zeilen):
            func zelle(_ tag: String, _ text: String, _ i: Int) -> String {
                let a = i < ausrichtung.count ? ausrichtung[i] : .links
                let stil = a == .mitte ? " style=\"text-align: center\"" : a == .rechts ? " style=\"text-align: right\"" : ""
                return "<\(tag)\(stil)>\(imSatz(text))</\(tag)>"
            }
            let k = kopf.enumerated().map { zelle("th", $1, $0) }.joined()
            let z = zeilen.map { "<tr>" + $0.enumerated().map { zelle("td", $1, $0) }.joined() + "</tr>" }.joined()
            return "<table><thead><tr>\(k)</tr></thead><tbody>\(z)</tbody></table>"
        case .code(_, let text), .diagramm(let text):
            return "<pre><code>\(maskiert(text))</code></pre>"
        case .formel(let text):
            return "<pre>\(maskiert(text))</pre>"
        case .trennlinie:
            return "<hr>"
        case .bild(let name):
            return "<p>\(maskiert(name))</p>"
        }
    }

    /// Formatierung im Satz: `Code`, **fett**, *kursiv*, ~~durchgestrichen~~, [Text](Adresse), [[Wikilink]].
    static func imSatz(_ text: String) -> String {
        // Code zuerst herausnehmen, damit darin nichts formatiert wird.
        var codes: [String] = []
        var rest = ""
        var drin = false
        var stueck = ""
        for z in text {
            if z == "`" {
                if drin {
                    codes.append(stueck)
                    rest += "\u{1}\(codes.count - 1)\u{2}"
                    stueck = ""
                } else if !stueck.isEmpty {
                    rest += stueck
                    stueck = ""
                }
                drin.toggle()
            } else if drin {
                stueck.append(z)
            } else {
                rest.append(z)
            }
        }
        if drin { rest += "`" + stueck }
        var s = maskiert(rest)
        func ersetzen(_ muster: String, _ vorlage: String) {
            guard let regex = try? NSRegularExpression(pattern: muster) else { return }
            s = regex.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: vorlage)
        }
        ersetzen(#"\[\[([^\]|#]+)(?:#[^\]|]*)?\|([^\]]+)\]\]"#, "$2")
        ersetzen(#"\[\[([^\]|#]+)(?:#[^\]]*)?\]\]"#, "$1")
        ersetzen(#"\[([^\]]+)\]\(((?:https?|mailto):[^)\s]+)\)"#, "<a href=\"$2\">$1</a>")
        ersetzen(#"\*\*(.+?)\*\*"#, "<strong>$1</strong>")
        ersetzen(#"__(.+?)__"#, "<strong>$1</strong>")
        ersetzen(#"(?<![\w*])\*(?!\s)(.+?)(?<!\s)\*(?![\w*])"#, "<em>$1</em>")
        ersetzen(#"(?<![\w_])_(?!\s)(.+?)(?<!\s)_(?![\w_])"#, "<em>$1</em>")
        ersetzen(#"~~(.+?)~~"#, "<del>$1</del>")
        for (i, code) in codes.enumerated() {
            s = s.replacingOccurrences(of: "\u{1}\(i)\u{2}", with: "<code>\(maskiert(code))</code>")
        }
        return s
    }

    public static func maskiert(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}
