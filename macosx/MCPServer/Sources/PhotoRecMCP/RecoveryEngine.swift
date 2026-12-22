import CRecovery
import Foundation
import MCP

/// Serializes all access to the C engines, which share global state.
actor RecoveryEngine {
    enum Job {
        case recovery(source: String, destination: String, started: Date)
        case search(source: String, started: Date)
        case image(source: String, destination: String, started: Date, state: ImageState)
    }

    let photorec: OpaquePointer
    let testdisk: OpaquePointer
    var job: Job?
    var lastResult: Value?
    /// Source selected in the TestDisk session. Kept so that search results survive
    /// between calls: selecting a disk again re-reads its partition table.
    private var testdiskSource: String?
    let log = LogCapture()

    init() {
        photorec = photorec_session_create()
        testdisk = testdisk_session_create()
        testdisk_session_set_read_only(testdisk, 1)
        testdisk_session_set_log_callback(testdisk, captureLog, Unmanaged.passUnretained(log).toOpaque())

        // The engines work in the app's support folder. Move to a subfolder so that
        // recovery sessions saved here do not replace the Mac app's photorec.ses.
        let directory = URL.applicationSupportDirectory.appending(path: "PhotoRec/mcp")
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        FileManager.default.changeCurrentDirectoryPath(directory.path)
    }

    // MARK: PhotoRec

    func listDisks() throws -> Value {
        try requireIdle()
        guard photorec_refresh_disks(photorec) >= 0 else { throw ToolError("Cannot list disks.") }
        let disks = photorecDisks().map { disk in
            Value.object([
                "source": .string(string(disk.device)),
                "description": .string(string(disk.description)),
                "serial": .string(string(disk.serial)),
            ])
        }
        var result: [String: Value] = ["disks": .array(disks)]
        if disks.isEmpty {
            result["note"] = "No readable disks. Raw devices need elevated privileges; disk image paths work without them."
        }
        return .object(result)
    }

    func listRecoveryTargets(source: String) throws -> Value {
        try requireIdle()
        try selectPhotorecSource(source)
        let targets = (0..<photorec_partition_count(photorec)).compactMap { index -> Value? in
            var info = photorec_partition_info_t()
            guard photorec_partition_info(photorec, index, &info) == 0 else { return nil }
            return .object([
                "target": .int(Int(index)),
                "type": .string(string(info.type_name)),
                "filesystem": .string(string(info.filesystem)),
                "label": .string(string(info.label)),
                "offset_bytes": .int(Int(info.offset_bytes)),
                "size_bytes": .int(Int(info.size_bytes)),
                "free_space_only_supported": .bool(info.free_space_supported != 0),
            ])
        }
        return ["targets": .array(targets)]
    }

    func listFileTypes() -> Value {
        let types = (0..<photorec_file_format_count(photorec)).compactMap { index -> Value? in
            var info = photorec_file_format_t()
            guard photorec_file_format_info(photorec, index, &info) == 0 else { return nil }
            return .object([
                "extension": .string(string(info.extension)),
                "description": .string(string(info.description)),
                "enabled_by_default": .bool(info.enable_by_default != 0),
            ])
        }
        return ["file_types": .array(types)]
    }

    func startRecovery(
        source: String, destination: String, target: Int?, fileTypes: [String]?, freeSpaceOnly: Bool
    ) throws -> Value {
        try requireIdle()
        try checkDestination(destination, source: source)
        try selectPhotorecSource(source)

        if let target {
            guard let index = Int32(exactly: target), photorec_select_partition(photorec, index) == 0 else {
                throw ToolError("No target \(target). Call list_recovery_targets.")
            }
        } else if photorec_partition_count(photorec) > 1 {
            throw ToolError("This source has several targets. Call list_recovery_targets and pass target.")
        }

        var info = photorec_partition_info_t()
        guard photorec_partition_info(photorec, photorec_selected_partition_index(photorec), &info) == 0 else {
            throw ToolError("No target to recover from.")
        }
        if freeSpaceOnly && info.free_space_supported == 0 {
            throw ToolError("free_space_only is not supported for this target's filesystem.")
        }
        try selectFileTypes(fileTypes)

        guard
            photorec_start_recovery(photorec, destination, info.mode_ext2, freeSpaceOnly ? 1 : 0, 0) == 0
        else { throw ToolError("Could not start recovery.") }
        job = .recovery(source: source, destination: destination, started: Date())
        lastResult = nil
        // Not status(): the new thread may not have cleared the previous job's counts yet.
        return ["job": "recovery", "state": "running"]
    }

    func continueRecovery(destination: String) throws -> Value {
        guard case .recovery(let source, _, let started) = job, photorec_is_paused(photorec) != 0 else {
            throw ToolError("No recovery is paused.")
        }
        try checkDestination(destination, source: source)
        guard photorec_continue_recovery(photorec, destination) == 0 else {
            throw ToolError("Could not continue recovery.")
        }
        job = .recovery(source: source, destination: destination, started: started)
        return status()
    }

    // MARK: TestDisk

    func findPartitions(source: String, mode: String, type: TableType?) throws -> Value {
        try requireIdle()
        try selectTestdiskSource(source)
        if let type, let index = TableType.allCases.firstIndex(of: type) {
            guard testdisk_set_arch(testdisk, Int32(index)) >= 0 else {
                throw ToolError("Cannot read the source as \(type.rawValue).")
            }
        }
        guard testdisk_analyse(testdisk) >= 0 else { throw ToolError("Cannot read the partition table.") }
        switch mode {
        case "table":
            return ["table_type": tableType(), "partitions": .array(testdiskPartitions())]
        case "quick", "deep":
            guard testdisk_start_search(testdisk, mode == "deep" ? 1 : 0) == 0 else {
                throw ToolError("Could not start the search.")
            }
            job = .search(source: source, started: Date())
            lastResult = nil
            return status()
        default:
            throw ToolError("mode must be table, quick or deep.")
        }
    }

    func listFiles(
        source: String, partition: Int, path: String, includeDeleted: Bool, offset: Int, limit: Int
    ) throws -> Value {
        try requireIdle()
        try openDirectory(source: source, partition: partition, path: path, includeDeleted: includeDeleted)
        let files = directoryEntries().filter { $0.name != "." && $0.name != ".." }
        let page = files.dropFirst(max(0, offset)).prefix(min(max(1, limit), 1000))
        return [
            "path": .string(path),
            "total": .int(files.count),
            "offset": .int(max(0, offset)),
            "files": .array(page.map { file in
                .object([
                    "name": .string(file.name),
                    "size_bytes": .int(file.size),
                    "directory": .bool(file.isDirectory),
                    "deleted": .bool(file.isDeleted),
                ])
            }),
        ]
    }

    func copyFiles(
        source: String, partition: Int, path: String, destination: String, includeDeleted: Bool
    ) throws -> Value {
        try requireIdle()
        try checkDestination(destination, source: source)
        var components = path.split(separator: "/").map(String.init)
        let name = components.popLast()
        try openDirectory(
            source: source, partition: partition, path: components.joined(separator: "/"),
            includeDeleted: includeDeleted)

        let status: Int32
        if let name {
            guard name != ".", name != "..", let file = directoryEntries().first(where: { $0.name == name })
            else { throw ToolError("\(path) was not found.") }
            status = testdisk_copy_file(testdisk, file.index, destination)
        } else {
            status = testdisk_copy_all(testdisk, destination)
        }
        guard status == 0 else {
            throw ToolError("Some files could not be copied. Check \(destination) for what was written.")
        }
        return ["copied": .string(path), "destination": .string(destination)]
    }

    // MARK: Jobs

    func waitForJob(seconds: Int) async throws -> Value {
        let deadline = Date().addingTimeInterval(TimeInterval(min(max(0, seconds), 60)))
        while isRunning, photorec_is_paused(photorec) == 0, Date() < deadline {
            try await Task.sleep(for: .milliseconds(200))
        }
        return status()
    }

    func stopJob() throws -> Value {
        switch job {
        case .recovery: photorec_request_stop(photorec)
        case .search, .image: testdisk_request_stop(testdisk)
        case nil: throw ToolError("No job is running.")
        }
        return ["stop_requested": true]
    }

    var isRunning: Bool {
        switch job {
        case .recovery: photorec_is_running(photorec) != 0
        case .search: testdisk_is_running(testdisk) != 0
        case .image(_, _, _, let state): state.result == nil
        case nil: false
        }
    }

    /// Reports the current job, and retires it once its thread has finished.
    func status() -> Value {
        switch job {
        case nil:
            return lastResult ?? ["state": "idle"]

        case .recovery(let source, let destination, let started):
            let running = isRunning
            let paused = photorec_is_paused(photorec) != 0
            var result: [String: Value] = [
                "job": "recovery",
                "source": .string(source),
                "destination": .string(destination),
                "elapsed_seconds": .int(Int(Date().timeIntervalSince(started))),
                "recovered_by_type": .object(fileStats()),
            ]
            if running {
                result["state"] = paused ? "paused" : "running"
                if paused {
                    result["note"] = "The destination is full or not writable. Call continue_recovery or stop_job."
                }
                return .object(result)
            }
            photorec_session_wait(photorec)
            // 0 is success and 1 is pstatus_t's "stopped".
            let code = photorec_last_status(photorec)
            result["state"] = code == 0 ? "finished" : code == 1 ? "stopped" : "failed"
            job = nil
            lastResult = .object(result)
            return .object(result)

        case .image(let source, let destination, let started, let state):
            let (done, total) = state.progress
            var result: [String: Value] = [
                "job": "image",
                "source": .string(source),
                "destination": .string(destination),
                "elapsed_seconds": .int(Int(Date().timeIntervalSince(started))),
                "bytes_done": .int(Int(done)),
                "bytes_total": .int(Int(total)),
            ]
            guard let code = state.result else {
                result["state"] = "running"
                return .object(result)
            }
            testdisk_session_set_progress_callback(testdisk, nil, nil)
            result["state"] = code == 0 ? "finished" : code == 1 ? "stopped" : "failed"
            if code == 0 { result["bytes_done"] = result["bytes_total"] }
            job = nil
            lastResult = .object(result)
            return .object(result)

        case .search(let source, let started):
            var result: [String: Value] = [
                "job": "partition_search",
                "source": .string(source),
                "elapsed_seconds": .int(Int(Date().timeIntervalSince(started))),
            ]
            if isRunning {
                result["state"] = "running"
                return .object(result)
            }
            testdisk_session_wait(testdisk)
            let code = testdisk_last_status(testdisk)
            result["state"] = code == 0 ? "finished" : code == 1 ? "stopped" : "failed"
            result["table_type"] = tableType()
            result["partitions"] = .array(testdiskPartitions())
            if testdisk_search_found(testdisk) == 0 {
                result["note"] = "The search found no partitions. These are from the partition table."
            }
            job = nil
            lastResult = .object(result)
            return .object(result)
        }
    }

    func requireIdle() throws {
        if job != nil { _ = status() }
        guard job == nil else {
            throw ToolError("A job is running. Wait for it with job_status, or call stop_job.")
        }
    }

    // MARK: Helpers

    private func photorecDisks() -> [photorec_disk_info_t] {
        (0..<photorec_disk_count(photorec)).compactMap { index in
            var info = photorec_disk_info_t()
            return photorec_disk_info(photorec, index, &info) == 0 ? info : nil
        }
    }

    private func selectPhotorecSource(_ source: String) throws {
        try requireAbsolute(source, "source")
        if let index = photorecDisks().firstIndex(where: { string($0.device) == source }) {
            guard photorec_select_disk(photorec, Int32(index)) == 0 else {
                throw ToolError("Cannot select \(source).")
            }
        } else if photorec_add_disk_image(photorec, source) != 0 {
            throw ToolError("Cannot open \(source). Check that it exists and is readable.")
        }
    }

    func selectTestdiskSource(_ source: String) throws {
        try requireAbsolute(source, "source")
        if testdiskSource == source { return }
        testdiskSource = nil
        let known = (0..<testdisk_disk_count(testdisk)).first { index in
            var info = testdisk_disk_info_t()
            return testdisk_disk_info(testdisk, index, &info) == 0 && string(info.device) == source
        }
        let status = known.map { testdisk_select_disk(testdisk, $0) } ?? testdisk_add_disk_image(testdisk, source)
        guard status >= 0 else {
            throw ToolError("Cannot open \(source). Check that it exists and is readable.")
        }
        testdiskSource = source
    }

    private func selectFileTypes(_ extensions: [String]?) throws {
        photorec_file_formats_restore_defaults(photorec)
        guard let extensions, !extensions.isEmpty else { return }
        photorec_file_formats_clear(photorec)
        var unknown = Set(extensions.map { $0.lowercased() })
        let wanted = unknown
        for index in 0..<photorec_file_format_count(photorec) {
            var info = photorec_file_format_t()
            guard photorec_file_format_info(photorec, index, &info) == 0 else { continue }
            let name = string(info.extension).lowercased()
            if wanted.contains(name) {
                _ = photorec_file_format_set_enabled(photorec, index, 1)
                unknown.remove(name)
            }
        }
        if !unknown.isEmpty {
            throw ToolError("Unknown file types: \(unknown.sorted().joined(separator: ", ")). Call list_file_types.")
        }
    }

    private func fileStats() -> [String: Value] {
        var stats: [String: Value] = [:]
        for index in 0..<photorec_file_stat_count(photorec) {
            var row = photorec_file_stat_t()
            if photorec_file_stat_info(photorec, index, &row) == 0 {
                stats[string(row.extension)] = .int(Int(row.recovered))
            }
        }
        return stats
    }

    func testdiskPartitions() -> [Value] {
        (0..<testdisk_partition_count(testdisk)).compactMap { index in
            var info = testdisk_partition_info_t()
            guard testdisk_partition_info(testdisk, index, &info) == 0 else { return nil }
            return .object([
                "partition": .int(Int(index)),
                "type": .string(string(info.type_name)),
                "filesystem": .string(string(info.filesystem)),
                "label": .string(string(info.label)),
                "offset_bytes": .int(Int(info.offset_bytes)),
                "size_bytes": .int(Int(info.size_bytes)),
            ])
        }
    }

    private struct Entry {
        let index: Int32
        let name: String
        let size: Int
        let isDirectory: Bool
        let isDeleted: Bool
    }

    private func directoryEntries() -> [Entry] {
        (0..<testdisk_file_count(testdisk)).compactMap { index in
            var info = testdisk_file_info_t()
            guard testdisk_file_info(testdisk, index, &info) == 0 else { return nil }
            return Entry(
                index: index, name: string(info.name), size: Int(info.size_bytes),
                isDirectory: info.is_dir != 0, isDeleted: info.is_deleted != 0)
        }
    }

    private func openDirectory(source: String, partition: Int, path: String, includeDeleted: Bool) throws {
        try selectTestdiskSource(source)
        // Selecting a partition closes any open directory, so this starts at the root.
        guard let index = Int32(exactly: partition), testdisk_select_partition(testdisk, index) == 0 else {
            throw ToolError("No partition \(partition). Call find_partitions.")
        }
        guard testdisk_list_files(testdisk, includeDeleted ? 1 : 0) >= 0 else {
            throw ToolError("Cannot list files on this filesystem.")
        }
        for component in path.split(separator: "/").map(String.init) {
            guard component != ".", component != "..",
                let entry = directoryEntries().first(where: { $0.name == component && $0.isDirectory }),
                testdisk_enter_directory(testdisk, entry.index) >= 0
            else { throw ToolError("Directory \(path) was not found.") }
        }
    }
}
