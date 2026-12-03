import Foundation

/// Sizes on disk as the app shows them, in German: "0 Byte", "42,5 GB".
public enum SizeText {
    private static let german = Locale(identifier: "de_DE")

    /// The system writes "42,5\u{A0}GB" with a no-break space but "0 Byte" with a plain one;
    /// the app uses one plain space everywhere, so texts and checks agree.
    public static func format(_ bytes: Int64) -> String {
        bytes.formatted(.byteCount(style: .file, spellsOutZero: false).locale(german))
            .replacingOccurrences(of: "\u{A0}", with: " ")
    }

    /// S-015: the Arbeitsspeicher as the system names it, in powers of 1 024: „16 GB“.
    public static func memory(_ bytes: UInt64) -> String {
        Int64(clamping: bytes).formatted(.byteCount(style: .memory, spellsOutZero: false).locale(german))
            .replacingOccurrences(of: "\u{A0}", with: " ")
    }
}
