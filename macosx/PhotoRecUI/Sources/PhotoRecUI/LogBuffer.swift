import Foundation

/// Collects engine log lines so the UI updates in batches, not once per line.
final class LogBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [String] = []

    /// Returns true when this is the first line waiting, so the caller schedules a flush.
    func push(_ line: String) -> Bool {
        lock.withLock {
            lines.append(line)
            return lines.count == 1
        }
    }

    func drain() -> [String] {
        lock.withLock {
            defer { lines = [] }
            return lines
        }
    }
}
