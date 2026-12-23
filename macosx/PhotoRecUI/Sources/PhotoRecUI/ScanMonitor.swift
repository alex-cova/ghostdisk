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
    /// Bytes this pass has covered, in whatever order it reads them.
    private(set) var scanned: UInt64 = 0
    /// Which squares of the map have been read.
    private(set) var readBlocks = Array(repeating: false, count: blockCount)
    @ObservationIgnored private var started = ContinuousClock.now
    @ObservationIgnored private var lastMoved = ContinuousClock.now
    @ObservationIgnored private var samples: [(time: ContinuousClock.Instant, position: UInt64)] = []

    var remaining: Duration? {
        guard isRunning, speed > 0, total > scanned else { return nil }
        return .seconds(Double(total - scanned) / speed)
    }

    var blocks: [Block] {
        guard total > 0 else { return Array(repeating: .waiting, count: Self.blockCount) }
        let current = block(at: position)
        return (0..<Self.blockCount).map { index in
            if isRunning && index == current { return .reading }
            if fileBlocks.contains(index) { return .hasFiles }
            return readBlocks[index] ? .scanned : .waiting
        }
    }

    func start() {
        position = 0
        scanned = 0
        readBlocks = Array(repeating: false, count: Self.blockCount)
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

    func record(offset: UInt64, partitionOffset: UInt64, size: UInt64, sectorSize: UInt32, pass: UInt32,
                scanned: UInt64, readBlocks: [Bool]) {
        guard isRunning else { return }
        if pass != self.pass {
            samples = []
        }
        self.pass = pass
        self.partitionOffset = partitionOffset
        self.sectorSize = UInt64(max(sectorSize, 1))
        total = size
        self.scanned = min(scanned, size)
        self.readBlocks = readBlocks
        // Between areas the engine reports no position.
        guard offset != UInt64.max else { return }
        let new = min(offset > partitionOffset ? offset - partitionOffset : 0, size)
        if new != position {
            lastMoved = .now
        }
        position = new
    }

    /// Called a few times a second, so time moves even when the drive does not answer.
    func tick() {
        guard isRunning else { return }
        let now = ContinuousClock.now
        elapsed = .seconds((now - started).components.seconds)
        stalled = Int((now - lastMoved).components.seconds)
        // A resumed scan must not count what it had already read towards its speed.
        guard total > 0 else { return }
        samples.append((now, scanned))
        samples.removeAll { now - $0.time > .seconds(15) }
        if let first = samples.first, now - first.time >= .seconds(2), scanned >= first.position {
            let seconds = Double((now - first.time).components.seconds)
            speed = seconds > 0 ? Double(scanned - first.position) / seconds : 0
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
            scanned = total
            readBlocks = Array(repeating: true, count: Self.blockCount)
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
