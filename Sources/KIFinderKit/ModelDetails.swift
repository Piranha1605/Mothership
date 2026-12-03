import Foundation

/// What the **Inspektor** shows for one **Modell**: labelled values in the order of the story,
/// „unbekannt“ where the files say nothing, the **Modelldateien**, and a note when other
/// models use some of the same files.
public struct ModelDetails: Sendable {
    public struct Row: Sendable, Hashable, Identifiable {
        public let label: String
        /// The text on screen.
        public let value: String
        /// False when the files do not say it: `value` is then „unbekannt“.
        public let isKnown: Bool
        /// The whole text, when `value` is long and shortened in the middle (a path).
        public let fullText: String?
        public var id: String { label }

        init(_ label: String, _ value: String?, fullText: String? = nil) {
            self.label = label
            self.value = value ?? ModelDetails.unknown
            isKnown = value != nil
            self.fullText = fullText
        }
    }

    /// One **Modelldatei** in the list under „Dateien“.
    public struct File: Sendable, Hashable, Identifiable {
        public let name: String
        public let path: String
        public let size: String
        /// The other models that use this file too.
        public let sharedWith: [String]
        public var id: String { path }
    }

    public let name: String
    /// Programm, Art, Rolle (only a Zusatz, S-011), Modellgröße, Komprimierungsstufe, Format, Kontextlänge, Größe, Geändert, Ort.
    public let rows: [Row]
    /// Biggest first.
    public let files: [File]
    /// „Wird auch von 2 anderen Modellen benutzt“, or nil when no other model uses its files.
    public let sharedNote: String?
    /// The names of those other models, for the note's tooltip.
    public let sharedWith: [String]

    /// The sentence under the values for a model that never goes to the Papierkorb: one of macOS (S-012),
    /// one its program removes only itself (S-013).
    public var trashNote: String?

    public static let unknown = "unbekannt"

    public init(model: Model, in result: ScanResult) {
        name = model.name
        rows = [
            Row("Programm", model.program.name),
            Row("Art", model.kind.title),
        ] + (model.addonRole.map { [Row("Rolle", $0.title)] } ?? []) + [
            Row("Modellgröße", model.parameterLabel),
            Row("Komprimierungsstufe", model.quantization),
            Row("Format", model.format?.title),
            Row("Kontextlänge", model.contextLength.map { "\(NumberText.format($0)) Token" }),
            // S-012: Apple Intelligence when part of its folders cannot be read.
            Row("Größe", model.isSizeKnown ? SizeText.format(model.size) : nil),
            // .distantPast: a file made without a date (tests); every file found on disk has one.
            Row("Geändert", model.modified == .distantPast ? nil : DateText.format(model.modified)),
            // "~" for the person's home folder; the whole path for the tooltip.
            Row("Ort", (model.location.path as NSString).abbreviatingWithTildeInPath, fullText: model.location.path),
        ]
        let others = result.modelsSharingFiles(with: model)
        // Biggest first: the weights lead, small configuration files follow.
        let folder = Self.folder(model.location)
        files = model.files.sorted { $0.size > $1.size }.map { file in
            File(name: Self.name(of: file.url, in: folder), path: file.url.path, size: SizeText.format(file.size),
                 sharedWith: others.filter { $0.files.contains { $0.id == file.id } }.map(\.name))
        }
        sharedWith = others.map(\.name)
        trashNote = model.isSystem ? "Gehört zu macOS. macOS erlaubt nicht, es in den Papierkorb zu legen."
            : model.removeCommand.map { "Wird von \(model.program.name) verwaltet. Entferne es dort mit „\($0)“." }
        sharedNote = switch others.count {
        case 0: nil
        case 1: "Wird auch von 1 anderen Modell benutzt"
        default: "Wird auch von \(others.count) anderen Modellen benutzt"
        }
    }

    /// S-012: in a model that is a folder (Core ML) its files are named by their way in it
    /// („AudioEncoder.mlmodelc/weights/weight.bin“): several parts have the same file names.
    private static func name(of file: URL, in folder: URL?) -> String {
        guard let folder, file.path.hasPrefix(folder.path + "/") else { return file.lastPathComponent }
        return String(file.path.dropFirst(folder.path.count + 1))
    }

    /// `location` when it is a folder (looked at once per model, not per file).
    private static func folder(_ location: URL) -> URL? {
        var isFolder: ObjCBool = false
        return FileManager.default.fileExists(atPath: location.path, isDirectory: &isFolder) && isFolder.boolValue ? location : nil
    }

    /// The value of the row with this label.
    public func value(_ label: String) -> String? {
        rows.first { $0.label == label }?.value
    }
}
