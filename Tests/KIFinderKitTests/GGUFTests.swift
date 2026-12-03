import Foundation
import Testing
import KIFinderKit

@Test("S-002 Eine GGUF-Datei wird an „GGUF“ + Version 2/3 erkannt; architecture, name, size_label, file_type werden gelesen",
      arguments: [UInt32(2), 3])
func ggufIsRecognisedAndRead(version: UInt32) throws {
    let folder = try makeTempFolder("gguf-\(version)")
    defer { try? FileManager.default.removeItem(at: folder) }
    // No file extension, like an Ollama blob.
    let file = try writeFile(folder.appending(path: "sha256-abc"),
                             bytes: ggufBytes(version: version, pairs: textModelPairs(
                                arch: "llama", name: "Llama 3.3 70B Instruct", sizeLabel: "70B", fileType: 15)),
                             size: 8_192)

    #expect(FileFormat.detect(fileAt: file) == .gguf)
    let meta = try #require(GGUF.read(fileAt: file))
    #expect(meta.version == version)
    #expect(meta.architecture == "llama")
    #expect(meta.name == "Llama 3.3 70B Instruct")
    #expect(meta.sizeLabel == "70B")
    #expect(meta.fileType == 15)
    #expect(meta.quantization == "Q4_K_M")
    #expect(meta.kind == .text)
}

@Test("S-002 Version 1, andere Dateien und kaputte Köpfe gelten nicht als GGUF-Modell")
func otherFilesAreNoGGUF() throws {
    let folder = try makeTempFolder("not-gguf")
    defer { try? FileManager.default.removeItem(at: folder) }
    let old = try writeFile(folder.appending(path: "old.gguf"), bytes: ggufBytes(version: 1, pairs: []))
    let text = try writeFile(folder.appending(path: "sha256-license"), bytes: Array("MIT License\n".utf8))
    let empty = try writeFile(folder.appending(path: "empty"), bytes: [])

    #expect(FileFormat.detect(fileAt: old) == nil)
    #expect(FileFormat.detect(fileAt: text) == nil)
    #expect(FileFormat.detect(fileAt: empty) == nil)
    #expect(GGUF.read(fileAt: text) == nil)
}

@Test("S-002 Ein abgeschnittener oder riesiger GGUF-Kopf bricht ab und behält, was vorher lesbar war")
func corruptHeadsStopSafely() throws {
    let folder = try makeTempFolder("gguf-corrupt")
    defer { try? FileManager.default.removeItem(at: folder) }
    let full = ggufBytes(pairs: textModelPairs(arch: "qwen3", name: "Qwen3 32B", sizeLabel: "32B", fileType: 15))
    // Cut in the middle of the tokenizer list: architecture and name stay readable.
    let cut = try writeFile(folder.appending(path: "cut"), bytes: Array(full.prefix(120)))
    let meta = try #require(GGUF.read(fileAt: cut))
    #expect(meta.architecture == "qwen3" && meta.name == "Qwen3 32B" && meta.sizeLabel == nil)

    // A string that claims to be 2^62 bytes long must not be read or allocated.
    let key = Array("general.name".utf8)
    let huge = ggufBytes(pairs: [("general.architecture", .string("llama"))], kvCount: 2)
        + UInt64(key.count).littleEndianBytes + key
        + UInt32(8).littleEndianBytes + UInt64(1 << 62).littleEndianBytes
    let bomb = try writeFile(folder.appending(path: "bomb"), bytes: huge, size: 4_096)
    let partial = try #require(GGUF.read(fileAt: bomb))
    #expect(partial.architecture == "llama" && partial.name == nil)

    // A key-value count far beyond any real model is no GGUF model.
    let absurd = try writeFile(folder.appending(path: "absurd"), bytes: ggufBytes(pairs: [], kvCount: 1 << 40))
    #expect(GGUF.read(fileAt: absurd) == nil)
}

private extension FixedWidthInteger {
    var littleEndianBytes: [UInt8] { withUnsafeBytes(of: littleEndian) { Array($0) } }
}

@Test("S-002 Angaben hinter einer Tokenliste mit 200 000 Einträgen werden gelesen")
func keysAfterLargeTokenizerAreRead() throws {
    let folder = try makeTempFolder("gguf-tokens")
    defer { try? FileManager.default.removeItem(at: folder) }
    // About 2.4 MB of strings: more than one read chunk.
    let tokens = (0..<200_000).map { "tok\($0)" }
    let file = try writeFile(folder.appending(path: "big.gguf"), bytes: ggufBytes(pairs: [
        ("general.architecture", .string("qwen3")),
        ("tokenizer.ggml.tokens", .strings(tokens)),
        ("general.size_label", .string("32B")),
        ("qwen3.pooling_type", .uint32(1)),
    ]))
    let meta = GGUF.read(fileAt: file)
    #expect(meta?.sizeLabel == "32B")
    #expect(meta?.kind == .embedding)
}
