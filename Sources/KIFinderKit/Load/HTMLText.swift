import Foundation

/// S-014: the little HTML reading the Laden page needs: texts between tags, attributes by pattern,
/// entities decoded. Not a parser: it looks only at links and text patterns, which change less
/// often than a page's layout (docs/research/ollama-bibliothek.md).
enum HTMLText {
    /// Every first capture group of `pattern` in `html`, in order.
    static func captures(_ pattern: String, in html: String, options: NSRegularExpression.Options = []) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return [] }
        let range = NSRange(html.startIndex..., in: html)
        return regex.matches(in: html, range: range).compactMap { match in
            Range(match.range(at: 1), in: html).map { String(html[$0]) }
        }
    }

    static func first(_ pattern: String, in html: String, options: NSRegularExpression.Options = []) -> String? {
        captures(pattern, in: html, options: options).first
    }

    /// The text a person reads: tags dropped, entities decoded, white space collapsed.
    static func text(_ html: String) -> String {
        let noTags = html.replacingOccurrences(of: "<[^>]*>", with: " ", options: .regularExpression)
        return decode(noTags).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    static func decode(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var result = text
        for (entity, character) in [("&quot;", "\""), ("&#39;", "'"), ("&#x27;", "'"), ("&apos;", "'"), ("&lt;", "<"),
                                    ("&gt;", ">"), ("&nbsp;", " ")] {
            result = result.replacingOccurrences(of: entity, with: character)
        }
        for number in Set(captures("&#([0-9]{1,7});", in: result)) {
            if let value = UInt32(number), let scalar = Unicode.Scalar(value) {
                result = result.replacingOccurrences(of: "&#\(number);", with: String(Character(scalar)))
            }
        }
        // Last, so „&amp;lt;“ stays „&lt;“.
        return result.replacingOccurrences(of: "&amp;", with: "&")
    }
}
