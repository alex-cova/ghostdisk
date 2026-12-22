import CRecovery
import Foundation
import MCP

/// Collects engine log lines, the only place boot sector checks report to.
final class LogCapture: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [String] = []

    func append(_ line: String) {
        lock.withLock {
            if lines.count < 200 { lines.append(line) }
        }
    }

    /// Returns the lines collected since the last call.
    func take() -> [String] {
        lock.withLock {
            defer { lines = [] }
            return lines
        }
    }
}

func captureLog(_ message: UnsafePointer<CChar>?, _ userdata: UnsafeMutableRawPointer?) {
    guard let message, let userdata else { return }
    let text = String(cString: message).trimmingCharacters(in: .newlines)
    if !text.isEmpty {
        Unmanaged<LogCapture>.fromOpaque(userdata).takeUnretainedValue().append(text)
    }
}

/// Progress and result of the thread writing an image.
final class ImageState: @unchecked Sendable {
    private let lock = NSLock()
    private var bytes: (done: UInt64, total: UInt64) = (0, 0)
    private var code: Int32?

    var progress: (done: UInt64, total: UInt64) {
        get { lock.withLock { bytes } }
        set { lock.withLock { bytes = newValue } }
    }

    var result: Int32? {
        get { lock.withLock { code } }
        set { lock.withLock { code = newValue } }
    }
}

private func imageProgress(_ progress: UnsafePointer<testdisk_progress_t>?, _ userdata: UnsafeMutableRawPointer?) {
    guard let progress, let userdata else { return }
    Unmanaged<ImageState>.fromOpaque(userdata).takeUnretainedValue().progress =
        (progress.pointee.offset_bytes, progress.pointee.disk_size_bytes)
}

/// The image thread is the only user of the session until it reports a result.
private struct Session: @unchecked Sendable {
    let pointer: OpaquePointer
}

enum BootAction: String, CaseIterable {
    case rebuild
    case repairFAT = "repair_fat"
    case repairMFT = "repair_mft"
    case initRoot = "init_root"
    case copyOriginalOverBackup = "copy_original_over_backup"
    case copyBackupOverOriginal = "copy_backup_over_original"

    /// The engine command; the copy commands are named per filesystem.
    func command(filesystem: String) throws -> String {
        let suffix: (original: String, backup: String)
        let name = filesystem.lowercased()
        if name.contains("ntfs") {
            suffix = ("originalntfs", "backupntfs")
        } else if name.contains("exfat") {
            suffix = ("originalexFAT", "backupexFAT")
        } else if name.contains("hfs") {
            suffix = ("originalhfsp", "backuphfsp")
        } else {
            suffix = ("originalfat", "backupfat")
        }
        return switch self {
        case .rebuild: "rebuildbs"
        case .repairFAT: "repairfat"
        case .repairMFT: "repairmft"
        case .initRoot: "initroot"
        case .copyOriginalOverBackup: suffix.original
        case .copyBackupOverOriginal: suffix.backup
        }
    }
}

enum TableType: String, CaseIterable {
    // In the order of the engine's partition table types.
    case intel, gpt, humax, mac, none, sun, xbox
}

enum PartitionStatus: String, CaseIterable {
    // In the order of the engine's status_type_t.
    case deleted, primary, bootable, logical, extended

    var code: Int32 { Int32(Self.allCases.firstIndex(of: self)!) }
}

extension RecoveryEngine {
    // MARK: Reading

    func createImage(source: String, destination: String, partition: Int?, overwrite: Bool) throws -> Value {
        try requireIdle()
        try requireAbsolute(destination, "destination")
        try checkDestination(URL(fileURLWithPath: destination).deletingLastPathComponent().path, source: source)
        if !overwrite && FileManager.default.fileExists(atPath: destination) {
            throw ToolError("destination exists. Pass overwrite to replace it.")
        }
        try selectTestdiskSource(source)
        if let partition { try selectPartition(partition) }

        let state = ImageState()
        testdisk_session_set_progress_callback(testdisk, imageProgress, Unmanaged.passUnretained(state).toOpaque())
        job = .image(source: source, destination: destination, started: Date(), state: state)
        lastResult = nil

        let session = Session(pointer: testdisk)
        let wholeDisk = partition == nil
        Thread.detachNewThread {
            state.result =
                wholeDisk
                ? testdisk_start_whole_disk_image(session.pointer, destination)
                : testdisk_start_image(session.pointer, destination)
        }
        return ["job": "image", "state": "running"]
    }

    func inspectBoot(source: String, partition: Int) throws -> Value {
        try requireIdle()
        try selectTestdiskSource(source)
        try selectPartition(partition)
        _ = log.take()
        let code = testdisk_boot_repair(testdisk, "dump")
        guard code == 0 else { throw ToolError("Boot sector checks are not available for this filesystem.") }
        return ["log": .array(log.take().map { .string($0) })]
    }

    // MARK: Writing

    func repairBoot(source: String, partition: Int, action: BootAction, confirm: String?) throws -> Value {
        try requireIdle()
        try selectTestdiskSource(source)
        let info = try selectPartition(partition)
        let command = try action.command(filesystem: string(info.filesystem))
        guard try confirmed(confirm, source: source) else {
            return preview(source, [
                "action": .string(action.rawValue),
                "partition": .int(partition),
                "filesystem": .string(string(info.filesystem)),
                "offset_bytes": .int(Int(info.offset_bytes)),
            ])
        }

        _ = log.take()
        let code = try whileWritable { testdisk_boot_repair(testdisk, command) }
        let messages: Value = .array(log.take().map { .string($0) })
        switch code {
        case 0: return ["written": true, "log": messages]
        case 1:
            return [
                "written": false,
                "note": "Nothing was changed: the action is not available for this partition, or there was nothing to repair.",
                "log": messages,
            ]
        case -3: throw ToolError("A write to the source failed. It may be partly written.")
        default: throw ToolError("Boot repair is not available for this filesystem.")
        }
    }

    func writePartitionTable(source: String, changes: [Int: PartitionStatus], confirm: String?) throws -> Value {
        try requireIdle()
        try selectTestdiskSource(source)
        let current = (0..<testdisk_partition_count(testdisk)).compactMap { index -> testdisk_partition_info_t? in
            var info = testdisk_partition_info_t()
            return testdisk_partition_info(testdisk, index, &info) == 0 ? info : nil
        }
        if let unknown = changes.keys.first(where: { !current.indices.contains($0) }) {
            throw ToolError("No partition \(unknown). Call find_partitions.")
        }

        var kept: [Value] = []
        var dropped: [Value] = []
        for (number, info) in current.enumerated() {
            let code = changes[number]?.code ?? info.status
            let status = PartitionStatus.allCases.first { $0.code == code }
            let row: Value = [
                "partition": .int(number),
                "status": .string(status?.rawValue ?? "other"),
                "filesystem": .string(string(info.filesystem)),
                "offset_bytes": .int(Int(info.offset_bytes)),
                "size_bytes": .int(Int(info.size_bytes)),
            ]
            if status == .deleted { dropped.append(row) } else { kept.append(row) }
        }
        guard !kept.isEmpty else {
            throw ToolError("Nothing to write: every partition is deleted. Use delete_partition_table to clear the table.")
        }
        guard try confirmed(confirm, source: source) else {
            return preview(source, [
                "table_type": tableType(),
                "will_write": .array(kept),
                "will_leave_out": .array(dropped),
            ])
        }

        let backedUp = testdisk_backup_partitions(testdisk) == 0
        for (number, status) in changes {
            _ = testdisk_set_partition_status(testdisk, Int32(number), status.code)
        }
        let code = try whileWritable { testdisk_write_partition_table(testdisk) }
        guard code == 0 else {
            for number in changes.keys {
                _ = testdisk_set_partition_status(testdisk, Int32(number), current[number].status)
            }
            throw ToolError(
                code == -2
                    ? "Nothing was written: this is not a valid partition structure."
                    : "Writing the partition table failed. The source may be partly written.")
        }
        return ["written": true, "backup_log_saved": .bool(backedUp), "partitions": .array(testdiskPartitions())]
    }

    func writeMBRCode(source: String, confirm: String?) throws -> Value {
        try requireIdle()
        try selectTestdiskSource(source)
        guard try confirmed(confirm, source: source) else {
            return preview(source, ["action": "Replace the MBR boot code."])
        }
        guard try whileWritable({ testdisk_write_mbr_code(testdisk) }) == 0 else {
            throw ToolError("Could not write MBR code. It only applies to Intel partition tables.")
        }
        return ["written": true]
    }

    func deletePartitionTable(source: String, confirm: String?) throws -> Value {
        try requireIdle()
        try selectTestdiskSource(source)
        guard try confirmed(confirm, source: source) else {
            return preview(source, [
                "action": "Clear the partition table.",
                "partitions": .array(testdiskPartitions()),
            ])
        }
        let backedUp = testdisk_backup_partitions(testdisk) == 0
        guard try whileWritable({ testdisk_delete_partition_table(testdisk) }) == 0 else {
            throw ToolError("Could not clear the partition table.")
        }
        return ["written": true, "backup_log_saved": .bool(backedUp)]
    }

    // MARK: Helpers

    func tableType() -> Value {
        let index = Int(testdisk_selected_arch_index(testdisk))
        return TableType.allCases.indices.contains(index) ? .string(TableType.allCases[index].rawValue) : "unknown"
    }

    @discardableResult
    private func selectPartition(_ number: Int) throws -> testdisk_partition_info_t {
        var info = testdisk_partition_info_t()
        guard let index = Int32(exactly: number), testdisk_select_partition(testdisk, index) == 0,
            testdisk_partition_info(testdisk, index, &info) == 0
        else { throw ToolError("No partition \(number). Call find_partitions.") }
        return info
    }

    private func confirmed(_ confirm: String?, source: String) throws -> Bool {
        guard let confirm, !confirm.isEmpty else { return false }
        guard confirm == source else { throw ToolError("confirm must repeat the source path exactly.") }
        return true
    }

    private func preview(_ source: String, _ details: [String: Value]) -> Value {
        var result = details
        result["written"] = false
        result["source"] = .string(source)
        result["next"] = "Nothing was written. After the user approves this, call again with confirm set to the source path."
        return .object(result)
    }

    /// The source is writable only while `operation` runs.
    private func whileWritable(_ operation: () -> Int32) throws -> Int32 {
        defer {
            _ = testdisk_set_writable(testdisk, 0)
            // PhotoRec caches what it read; make it open the source again.
            _ = photorec_refresh_disks(photorec)
        }
        guard testdisk_set_writable(testdisk, 1) == 0 else {
            throw ToolError("Cannot open the source for writing. Check permissions, and unmount its volumes.")
        }
        return operation()
    }
}
