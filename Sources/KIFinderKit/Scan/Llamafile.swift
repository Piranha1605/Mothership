import Foundation

/// A llamafile: one program for macOS, Linux and Windows (an APE, „Actually Portable Executable“)
/// with the GGUF weights stored in a zip at its end (docs/research/dateiformate.md). Only a
/// llamafile with a stored `.gguf` entry is a **Modelldatei**; one without (the bare program) is not.
/// Reads the first bytes, the end of the file and the zip's directory, never the weights.
enum Llamafile {
    /// What an APE starts with (`MZqFpD='`, older and debug builds `jartsr='`, `APEDBG='`).
    static let magics = ["MZqFpD='", "jartsr='", "APEDBG='"].map { Array($0.utf8) }
    /// The zip's end record lies in the last 64 KB (22 bytes plus a comment of at most 65 535).
    private static let tailLength: UInt64 = 22 + 65_535 + 20
    /// The zip directory of a real llamafile has a handful of entries.
    private static let maxDirectory: UInt64 = 16 << 20

    static func isProgram(prefix: [UInt8]) -> Bool {
        magics.contains { prefix.count >= $0.count && prefix.starts(with: $0) }
    }

    /// Where the embedded GGUF weights start, or nil when the file holds none.
    static func ggufOffset(fileAt url: URL) -> UInt64? {
        guard let info = ModelFile.regularFile(at: url), let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        let size = UInt64(info.st_size)
        func read(_ offset: UInt64, _ count: UInt64) -> [UInt8]? {
            guard offset <= size, count <= size - offset, (try? handle.seek(toOffset: offset)) != nil,
                  let data = try? handle.read(upToCount: Int(count)), data.count == Int(count) else { return nil }
            return Array(data)
        }
        let tailStart = size > tailLength ? size - tailLength : 0
        guard let tail = read(tailStart, size - tailStart),
              let end = lastIndex(of: [0x50, 0x4b, 0x05, 0x06], in: tail), end + 22 <= tail.count else { return nil }
        var directory = (offset: UInt64(tail.u32(end + 16)), size: UInt64(tail.u32(end + 12)))
        // ZIP64: the locator right before the end record points at the 64-bit end record.
        if directory.offset == 0xFFFF_FFFF || directory.size == 0xFFFF_FFFF {
            guard end >= 20, tail.u32(end - 20) == 0x0706_4b50, let record = read(tail.u64(end - 12), 56),
                  record.u32(0) == 0x0606_4b50 else { return nil }
            directory = (record.u64(48), record.u64(40))
        }
        guard directory.size <= maxDirectory, let entries = read(directory.offset, directory.size) else { return nil }
        var at = 0
        while at + 46 <= entries.count, entries.u32(at) == 0x0201_4b50 {
            let nameLength = Int(entries.u16(at + 28)), extraLength = Int(entries.u16(at + 30))
            let commentLength = Int(entries.u16(at + 32))
            guard at + 46 + nameLength + extraLength <= entries.count else { return nil }
            let name = String(decoding: entries[(at + 46)..<(at + 46 + nameLength)], as: UTF8.self)
            // Only a stored (uncompressed) entry can hold weights that llama.cpp maps from the file.
            if name.lowercased().hasSuffix(".gguf"), entries.u16(at + 10) == 0 {
                var local = UInt64(entries.u32(at + 42))
                if local == 0xFFFF_FFFF {
                    let extra = Array(entries[(at + 46 + nameLength)..<(at + 46 + nameLength + extraLength)])
                    guard let zip64 = zip64LocalOffset(extra: extra, sizesInExtra: (entries.u32(at + 24) == 0xFFFF_FFFF ? 1 : 0)
                                                        + (entries.u32(at + 20) == 0xFFFF_FFFF ? 1 : 0)) else { return nil }
                    local = zip64
                }
                guard let header = read(local, 30), header.u32(0) == 0x0403_4b50 else { return nil }
                let data = local + 30 + UInt64(header.u16(26)) + UInt64(header.u16(28))
                guard let start = read(data, 8), GGUF.version(prefix: start) != nil else { return nil }
                return data
            }
            at += 46 + nameLength + extraLength + commentLength
        }
        return nil
    }

    /// The local header offset in a ZIP64 extra field (id 1): after the sizes that did not fit.
    private static func zip64LocalOffset(extra: [UInt8], sizesInExtra: Int) -> UInt64? {
        var at = 0
        while at + 4 <= extra.count {
            let id = extra.u16(at), length = Int(extra.u16(at + 2))
            if id == 1 {
                let field = at + 4 + 8 * sizesInExtra
                return field + 8 <= at + 4 + length && field + 8 <= extra.count ? extra.u64(field) : nil
            }
            at += 4 + length
        }
        return nil
    }

    private static func lastIndex(of signature: [UInt8], in bytes: [UInt8]) -> Int? {
        guard bytes.count >= signature.count else { return nil }
        return stride(from: bytes.count - signature.count, through: 0, by: -1).first { bytes[$0..<$0 + signature.count].elementsEqual(signature) }
    }
}

private extension Array where Element == UInt8 {
    func u16(_ at: Int) -> UInt16 { UInt16(self[at]) | UInt16(self[at + 1]) << 8 }
    func u32(_ at: Int) -> UInt32 { (0..<4).reduce(UInt32(0)) { $0 | UInt32(self[at + $1]) << (8 * $1) } }
    func u64(_ at: Int) -> UInt64 { (0..<8).reduce(UInt64(0)) { $0 | UInt64(self[at + $1]) << (8 * $1) } }
}
