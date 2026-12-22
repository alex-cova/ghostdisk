import Foundation

/// Position, speed and the block map of the current scan.
@MainActor
@Observable
final class ScanMonitor {
    enum Block {
        case waiting
        case scanned
        case hasFiles
        case reading
    }

    static let blockCount = 600

    private(set) var position: UInt64 = 0
    private(set) var total: UInt64 = 0
    private(set) var sectorSize: UInt64 = 512
    private(set) var pass: UInt32 = 0
    private(set) var elapsed: Duration = .zero
    /// Bytes per second over the last few seconds; 0 when not known.
    private(set) var speed = 0.0
    /// Seconds since the position last moved.
    private(set) var stalled = 0
    private(set) var isRunning = false
    private(set) var fileBlocks: Set<Int> = []

    @ObservationIgnored private var partitionOffset: UInt64 = 0
    /// Furthest point reached in this pass; the engine steps back to retry files.
    private(set) var reached: UInt64 = 0
    @ObservationIgnored private var started = ContinuousClock.now
    @ObservationIgnored private var lastMoved = ContinuousClock.now
    @ObservationIgnored private var samples: [(time: ContinuousClock.Instant, position: UInt64)] = []

    var remaining: Duration? {
        guard isRunning, speed > 0, total > reached else { return nil }
        return .seconds(Double(total - reached) / speed)
    }

    var blocks: [Block] {
        guard total > 0 else { return Array(repeating: .waiting, count: Self.blockCount) }
        let done = block(at: reached)
        let current = block(at: position)
        return (0..<Self.blockCount).map { index in
            if isRunning && index == current { return .reading }
            if fileBlocks.contains(index) { return .hasFiles }
            return index < done || reached >= total ? .scanned : .waiting
        }
    }

    func start() {
        position = 0
        reached = 0
        total = 0
        pass = 0
        speed = 0
        stalled = 0
        elapsed = .zero
        fileBlocks = []
        samples = []
        started = .now
        lastMoved = .now
        isRunning = true
    }

    func record(offset: UInt64, partitionOffset: UInt64, size: UInt64, sectorSize: UInt32, pass: UInt32) {
        guard isRunning else { return }
        if pass != self.pass {
            reached = 0
            samples = []
        }
        self.pass = pass
        self.partitionOffset = partitionOffset
        self.sectorSize = UInt64(max(sectorSize, 1))
        total = size
        let new = min(offset > partitionOffset ? offset - partitionOffset : 0, size)
        if new != position {
            lastMoved = .now
        }
        position = new
        reached = max(reached, new)
    }

    /// Called a few times a second, so time moves even when the drive does not answer.
    func tick() {
        guard isRunning else { return }
        let now = ContinuousClock.now
        elapsed = .seconds((now - started).components.seconds)
        stalled = Int((now - lastMoved).components.seconds)
        samples.append((now, reached))
        samples.removeAll { now - $0.time > .seconds(15) }
        if let first = samples.first, now - first.time >= .seconds(2), reached >= first.position {
            let seconds = Double((now - first.time).components.seconds)
            speed = seconds > 0 ? Double(reached - first.position) / seconds : 0
        }
    }

    /// PhotoRec names each file after the sector it starts at, such as f0000305.jpg.
    func mark(_ files: [RecoveredFile]) {
        guard total > 0 else { return }
        fileBlocks = Set(files.compactMap { file in
            guard let sector = UInt64(file.name.dropFirst().prefix(while: \.isNumber)) else { return nil }
            return block(at: sector * sectorSize)
        })
    }

    func finish(completed: Bool) {
        tick()
        if completed {
            reached = total
            position = total
        }
        isRunning = false
        speed = 0
        stalled = 0
    }

    private func block(at bytes: UInt64) -> Int {
        guard total > 0 else { return 0 }
        return min(Int(Double(bytes) / Double(total) * Double(Self.blockCount)), Self.blockCount - 1)
    }
}
