import Foundation

/// Reads the head of a file front to back in chunks, with a hard limit on how far it
/// goes, so a corrupt or hostile head can never make it read gigabytes or allocate
/// huge buffers. Skipping past bytes seeks instead of reading when it can.
struct HeadReader {
    enum Failure: Error { case endOfFile, limitReached, unreadable }

    private let handle: FileHandle
    private let limit: UInt64
    private let chunk = 1 << 20
    private var buffer: [UInt8] = []
    /// File offset of `buffer[0]`.
    private var bufferStart: UInt64 = 0
    /// File offset of the next byte to read.
    private(set) var position: UInt64 = 0
    /// Byte order of numbers; GGUF files may be big endian.
    var bigEndian = false

    /// Opens `url` for reading at most `limit` bytes from `start` (a GGUF inside a llamafile starts later).
    init(url: URL, limit: UInt64, start: UInt64 = 0) throws {
        guard let handle = try? FileHandle(forReadingFrom: url) else { throw Failure.unreadable }
        self.handle = handle
        let (end, overflow) = start.addingReportingOverflow(limit)
        self.limit = overflow ? .max : end
        position = start
        bufferStart = start
    }

    func close() { try? handle.close() }

    /// The next `count` bytes.
    mutating func bytes(_ count: Int) throws -> ArraySlice<UInt8> {
        guard position + UInt64(count) <= limit else { throw Failure.limitReached }
        try fill(count)
        let start = Int(position - bufferStart)
        position += UInt64(count)
        return buffer[start..<start + count]
    }

    mutating func skip(_ count: UInt64) throws {
        let (end, overflow) = position.addingReportingOverflow(count)
        guard !overflow, end <= limit else { throw Failure.limitReached }
        position = end
    }

    mutating func integer<T: FixedWidthInteger>(_: T.Type) throws -> T {
        let raw = try bytes(MemoryLayout<T>.size)
        var value = T.zero
        for byte in raw.reversed() { value = value << 8 | T(truncatingIfNeeded: byte) }  // little endian
        return bigEndian ? value.byteSwapped : value
    }

    /// Makes sure `count` bytes from `position` are in the buffer.
    private mutating func fill(_ count: Int) throws {
        let have = bufferStart + UInt64(buffer.count)
        if position >= bufferStart, position + UInt64(count) <= have { return }
        // Keep the unread part, drop the rest, then read on from where the buffer ends.
        if position >= bufferStart, position < have {
            buffer.removeFirst(Int(position - bufferStart))
        } else {
            buffer.removeAll(keepingCapacity: true)
            do { try handle.seek(toOffset: position) } catch { throw Failure.unreadable }
        }
        bufferStart = position
        while buffer.count < count {
            let next: Data?
            do { next = try handle.read(upToCount: max(chunk, count - buffer.count)) } catch { throw Failure.unreadable }
            guard let next, !next.isEmpty else { throw Failure.endOfFile }
            buffer += next
        }
    }
}
