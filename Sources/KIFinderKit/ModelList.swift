import Foundation

/// What the model list shows of a page: the models that fit the search, in the chosen order.
public enum ModelList {
    /// The text of the column „Größe“: „unbekannt“ when the files could not all be read (S-012).
    public static func sizeText(_ model: Model) -> String {
        model.isSizeKnown ? SizeText.format(model.size) : ModelDetails.unknown
    }

    /// Biggest first (the brief: „die größten oben“).
    public static var defaultOrder: [KeyPathComparator<Model>] { [KeyPathComparator(\Model.size, order: .reverse)] }

    /// The orders Darstellung > Sortieren nach offers; a header click gives the same.
    public enum Column: CaseIterable, Sendable {
        case name, size, modified

        public var title: String {
            switch self {
            case .name: "Name"
            case .size: "Größe"
            case .modified: "Geändert"
            }
        }

        /// Names A to Z, sizes biggest first, dates newest first.
        public var order: [KeyPathComparator<Model>] {
            switch self {
            case .name: [nameOrder]
            case .size: defaultOrder
            case .modified: [KeyPathComparator(\Model.modified, order: .reverse)]
            }
        }
    }

    /// Names as people read them („Ä“ next to „A“, „Modell 10“ after „Modell 9“), as in the Finder.
    public static var nameOrder: KeyPathComparator<Model> { KeyPathComparator(\Model.name, comparator: .localizedStandard) }

    /// The models whose name, **Programm** or **Art** contain every word of `query`,
    /// whatever the case or accents („qwen“ finds „Qwen3“, „bild“ the Art „Bild“).
    /// An empty query keeps every model.
    /// `extra`: weitere Wörter je Modell, etwa die Art in der Sprache der Oberfläche (Mothership, S-044).
    public static func matching(_ models: [Model], query: String, extra: (Model) -> [String] = { _ in [] }) -> [Model] {
        let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return models }
        return models.filter { model in
            let fields = [model.name, model.program.name, model.kind.title] + extra(model)
            return words.allSatisfy { word in
                fields.contains { $0.range(of: word, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
            }
        }
    }

    /// `models` in `order`; equal ones by name, so the list never jumps between searches.
    /// Then by name (`nameOrder`) and last by id, so two models never swap places.
    public static func sorted(_ models: [Model], by order: [KeyPathComparator<Model>]) -> [Model] {
        models.sorted(using: order + [nameOrder, KeyPathComparator(\Model.id)])
    }
}
