import Foundation

/// The bytes of a file laid out as a hex editor shows them, read one page at a time
/// so that a file of any size can be inspected.
enum HexDump {
    static let pageSize = 65_536

    struct Page: Sendable {
        let data: Data
        let fileSize: UInt64
    }

    /// Nil if the file cannot be opened or read.
    static func read(_ url: URL, at offset: UInt64) async -> Page? {
        await Task.detached(priority: .userInitiated) { () -> Page? in
            guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
            defer { try? handle.close() }
            do {
                let size = try handle.seekToEnd()
                try handle.seek(toOffset: offset)
                return Page(data: try handle.read(upToCount: pageSize) ?? Data(), fileSize: size)
            } catch {
                return nil
            }
        }.value
    }

    /// "00000010  41 42 00     AB." for the row starting `start` bytes into `data`.
    static func line(_ data: Data, start: Int, width: Int, offset: UInt64) -> String {
        let bytes = data.dropFirst(start).prefix(width)
        let hex = bytes.map { String(format: "%02X", $0) }.joined(separator: " ")
        let characters = String(bytes.map { (0x20...0x7E).contains($0) ? Character(UnicodeScalar($0)) : "." })
        let padding = String(repeating: " ", count: width * 3 - 1 - hex.count)
        return String(format: "%08llX", offset + UInt64(start)) + "  " + hex + padding + "  " + characters
    }
}
