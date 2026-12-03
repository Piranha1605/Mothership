import Foundation
import Testing
import KIFinderKit

/// A model with one file of `size` bytes; only name, program, Art and size matter here.
private func model(_ name: String, _ program: Program, kind: ModelKind = .text, size: Int64, inode: UInt64) -> Model {
    let url = URL(fileURLWithPath: "/tmp/KIFinder-unit-list/\(inode)")
    return Model(id: url.path, name: name, program: program,
                 files: [ModelFile(url: url, size: size, id: FileID(device: 1, inode: inode))],
                 location: url, info: ModelFileInfo(format: .gguf, kind: kind))
}

private let models = [
    model("Qwen3 235B A22B", .lmStudio, size: 142_600_000_000, inode: 1),
    model("qwen3:32b", .ollama, size: 20_200_000_000, inode: 2),
    model("llama3.3:70b", .ollama, size: 42_500_000_000, inode: 3),
    model("Gemma 3 12B It", .lmStudio, size: 7_300_000_000, inode: 4),
    model("nomic-embed-text-v1.5", .anythingLLM, kind: .embedding, size: 146_000_000, inode: 5),
    model("Pirate Style – LoRA", .lmStudio, kind: .addon, size: 60_000_000, inode: 6),
]

@Test("S-006 Suche „qwen“ findet Modelle unabhängig von Groß-/Kleinschreibung in Name und Programm")
func searchIgnoresCaseInNameProgramAndArt() {
    let names = { (query: String) in Set(ModelList.matching(models, query: query).map(\.name)) }

    #expect(names("qwen") == ["Qwen3 235B A22B", "qwen3:32b"])
    #expect(names("QWEN") == ["Qwen3 235B A22B", "qwen3:32b"])
    #expect(names("ollama") == ["qwen3:32b", "llama3.3:70b"])
    #expect(names("einbettung") == ["nomic-embed-text-v1.5"])
    // Every word has to fit somewhere: "lm studio" is not AnythingLLM.
    #expect(names("  lm   studio ") == ["Qwen3 235B A22B", "Gemma 3 12B It", "Pirate Style – LoRA"])
    #expect(names("studio zusatz") == ["Pirate Style – LoRA"])
    #expect(names("mistral").isEmpty)
    #expect(names("").count == models.count)
}

@Test("S-006 Sortierung nach Größe absteigend ist der Standard; gleich große nach Name")
func biggestFirstThenByName() {
    let same = [model("b-modell", .jan, size: 5_000, inode: 10), model("A-Modell", .gpt4All, size: 5_000, inode: 11),
                model("c-modell", .ollama, size: 9_000, inode: 12), model("Ä-Modell", .localAI, size: 5_000, inode: 13)]

    let sorted = ModelList.sorted(same, by: ModelList.defaultOrder).map(\.name)

    #expect(sorted == ["c-modell", "A-Modell", "Ä-Modell", "b-modell"])
    // Sorting by name: the person's order, not byte order ("Ä" next to "A", not after "z").
    let byName = ModelList.sorted(same, by: [KeyPathComparator(\Model.name, comparator: .localizedStandard)]).map(\.name)
    #expect(byName == ["A-Modell", "Ä-Modell", "b-modell", "c-modell"])
}
