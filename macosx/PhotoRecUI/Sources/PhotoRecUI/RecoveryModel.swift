import Foundation
import AppKit
import CPhotoRec

private func stringFromCStringBuffer<T>(_ value: T) -> String {
    withUnsafePointer(to: value) { ptr in
        String(cString: UnsafeRawPointer(ptr).assumingMemoryBound(to: CChar.self))
    }
}

@MainActor
@Observable
final class RecoveryModel {
    var disks: [DiskRow] = []
    var partitions: [PartitionRow] = []
    var selectedDiskIndex: Int = 0
    var selectedPartitionIndex: Int = 0
    var selectedDiskID: String?
    var selectedPartitionID: String?
    var destinationURL: URL?
    var recoveredFolderURL: URL?
    var modeExt2 = false
    var freeSpaceOnly = false
    var freeSpaceSupported = false
    var isRecovering = false
    var isPaused = false
    var isRefreshing = false
    var progress: Double = 0
    var findingOffset = false
    var statusMessage = "Select a disk and destination folder."
    var version = String(cString: photorec_version_string())
    var releaseDate = String(cString: photorec_date_string())
    var logPath = String(cString: photorec_log_path())
    var confirmDestinationConflict = false
    var confirmInternalScan = false
    @ObservationIgnored private var acceptedInternalScan = false
    @ObservationIgnored private var pendingInternalResume = false
    var showFormats = false
    var isShowingResults = false
    let recovered = RecoveredList()
    let monitor = ScanMonitor()
    /// Sort a finished scan into one folder per file type, not recup_dir folders.
    var groupByType = UserDefaults.standard.object(forKey: "groupByType") as? Bool ?? true {
        didSet { UserDefaults.standard.set(groupByType, forKey: "groupByType") }
    }
    var skipSmallFiles = UserDefaults.standard.bool(forKey: "skipSmallFiles") {
        didSet { UserDefaults.standard.set(skipSmallFiles, forKey: "skipSmallFiles") }
    }
    var minimumSize = UserDefaults.standard.object(forKey: "minimumSize") as? Double ?? 1 {
        didSet { UserDefaults.standard.set(minimumSize, forKey: "minimumSize") }
    }
    var minimumSizeUnit = SizeUnit(rawValue: UserDefaults.standard.string(forKey: "minimumSizeUnit") ?? "") ?? .megabytes {
        didSet { UserDefaults.standard.set(minimumSizeUnit.rawValue, forKey: "minimumSizeUnit") }
    }

    var minimumBytes: UInt64 {
        guard skipSmallFiles, minimumSize > 0 else { return 0 }
        return UInt64(min(minimumSize * minimumSizeUnit.bytes, 1e15))
    }

    /// One per destination: a scan can move to another folder when the first fills up.
    @ObservationIgnored private var scanFolders: [RecoveredFolders] = []
    var phase = ScanPhase.finished
    @ObservationIgnored private var stopRequestedAt: Date?
    /// Extensions to keep; empty keeps everything File Formats selects.
    var keepExtensions = UserDefaults.standard.string(forKey: "keepExtensions") ?? "" {
        didSet { UserDefaults.standard.set(keepExtensions, forKey: "keepExtensions") }
    }
    var scanOrder = ScanOrder.beginning
    /// Where a "from a position" scan starts.
    var scanStartPercent = 50.0
    /// Ids of the ignore sets that are switched on.
    var activeIgnoreSets = Set(UserDefaults.standard.stringArray(forKey: "activeIgnoreSets") ?? []) {
        didSet { UserDefaults.standard.set(activeIgnoreSets.sorted(), forKey: "activeIgnoreSets") }
    }
    /// Ignore sets the user saved, listed after the built-in ones.
    var customIgnoreSets = IgnoreSet.load() {
        didSet { IgnoreSet.save(customIgnoreSets) }
    }
    /// Extensions to ignore that are not saved as a set.
    var ignoreExtensions = UserDefaults.standard.string(forKey: "ignoreExtensions") ?? "" {
        didSet { UserDefaults.standard.set(ignoreExtensions, forKey: "ignoreExtensions") }
    }

    /// Everything the next scan ignores, from the active sets and the typed extensions.
    var ignoredExtensions: Set<String> {
        let sets = (IgnoreSet.builtIn + customIgnoreSets).filter { activeIgnoreSets.contains($0.id) }
        return Set((sets.map(\.extensions) + [ignoreExtensions]).flatMap(FileTypeFilter.parse))
    }

    func toggleIgnoreSet(_ set: IgnoreSet) {
        if activeIgnoreSets.remove(set.id) == nil {
            activeIgnoreSets.insert(set.id)
        }
    }

    /// Saves the typed extensions as a set of their own and switches it on.
    func saveIgnoreSet(named name: String) {
        let extensions = FileTypeFilter.parse(ignoreExtensions)
        let name = name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, !extensions.isEmpty else { return }
        let set = IgnoreSet(id: UUID().uuidString, name: name, extensions: extensions.joined(separator: ", "))
        customIgnoreSets.append(set)
        activeIgnoreSets.insert(set.id)
        ignoreExtensions = ""
    }

    func deleteIgnoreSet(_ set: IgnoreSet) {
        customIgnoreSets.removeAll { $0.id == set.id }
        activeIgnoreSets.remove(set.id)
    }

    @ObservationIgnored private var formatsBeforeFilter: [Bool]?
    var showAbout = false
    var showResumePrompt = false
    var showDestinationRetry = false
    var showLog = false
    var destinationRetryMessage = ""
    var formats: [FormatRow] = []
    var formatsRevision = 0
    var savedSessionDevice = ""
    var logLines: [LogLine] = []
    var pendingResume = false

    var canStartRecovery: Bool {
        destinationURL != nil && !partitions.isEmpty && !isRecovering && !isRefreshing && !isCheckingDestination
    }

    private var session: OpaquePointer?
    private var pollTask: Task<Void, Never>?
    private var resumeAfterConflict = false
    @ObservationIgnored private var pendingImages: [URL] = []
    private(set) var isCheckingDestination = false
    private var nextLogID = 0
    @ObservationIgnored nonisolated let logBuffer = LogBuffer()

    isolated deinit {
        pollTask?.cancel()
        destroySession()
    }

    func deactivateEngine() {
        guard !isRecovering, !isRefreshing else { return }
        pollTask?.cancel()
        destroySession()
    }

    /// The device or image path of the selected disk, to carry over to the other mode.
    var selectedDevice: String? {
        disks.first(where: { $0.id == selectedDiskID })?.device
    }

    /// Selects `device` again, opening it first if it is an image this engine has not seen.
    private func restoreSelection(_ device: String) async {
        if let index = disks.firstIndex(where: { $0.device == device }) {
            if index != selectedDiskIndex {
                await loadDisk(index)
            }
        } else if !device.hasPrefix("/dev/") {
            addDiskImage(url: URL(fileURLWithPath: device))
        }
    }

    func activateEngine(selecting device: String? = nil) {
        guard session == nil else { return }
        session = photorec_session_create()
        logPath = String(cString: photorec_log_path())
        if let session {
            photorec_session_set_log_callback(session, logCallback, Unmanaged.passUnretained(self).toOpaque())
        }
        Task { @MainActor in
            await refreshDisksAsync()
            if let device {
                await restoreSelection(device)
            }
            reloadFormats()
            checkSavedSession()
            openPendingImages()
        }
    }

    private func openPendingImages() {
        guard session != nil, !isRefreshing, !isRecovering, !pendingImages.isEmpty else { return }
        addDiskImage(url: pendingImages.removeFirst())
    }

    private func destroySession() {
        if let session {
            photorec_session_set_progress_callback(session, nil, nil)
            photorec_session_set_log_callback(session, nil, nil)
            photorec_request_stop(session)
            photorec_session_destroy(session)
        }
        session = nil
    }

    func refreshDisks() {
        Task { @MainActor in
            await refreshDisksAsync()
        }
    }

    func refreshDisksAsync() async {
        guard let session, !isRecovering, !isRefreshing else { return }
        isRefreshing = true
        statusMessage = "Scanning disks…"
        let previous = disks.first { $0.id == selectedDiskID }.map { (device: $0.device, serial: $0.serial) }
        let diskSession = session
        // photorec_refresh_disks blocks on disk I/O, so it must leave the main actor.
        let count = await Task.detached(priority: .userInitiated) {
            Int(photorec_refresh_disks(diskSession))
        }.value
        isRefreshing = false
        if count < 0 {
            statusMessage = "Could not refresh disks while recovery is running."
            return
        }
        await reloadDiskList(preferredIndex: 0, keeping: previous)
        if disks.isEmpty {
            partitions = []
            selectedDiskID = nil
            selectedPartitionID = nil
            statusMessage = "No disks detected. Grant Full Disk Access or add a disk image."
        } else {
            statusMessage = "Select a disk and destination folder."
        }
    }

    func selectDisk(id: String?) {
        guard !isRecovering else { return }
        guard let id, let index = disks.firstIndex(where: { $0.id == id }) else { return }
        // List selection writes selectedDiskID first; skip if this disk is already active.
        guard index != selectedDiskIndex || selectedDiskID != id else { return }
        selectDisk(index)
    }

    func selectDisk(_ index: Int) {
        Task { @MainActor in
            await loadDisk(index)
        }
    }

    /// Reads the disk's partitions off the main thread. `isRefreshing` keeps everything else out.
    private func loadDisk(_ index: Int) async {
        guard let session, !isRecovering, !isRefreshing, disks.indices.contains(index) else { return }
        isRefreshing = true
        selectedDiskIndex = index
        selectedDiskID = disks[index].id
        partitions = []
        statusMessage = "Reading the disk\u{2026}"
        _ = await Task.detached(priority: .userInitiated) {
            photorec_select_disk(session, Int32(index))
        }.value
        isRefreshing = false
        reloadPartitions()
        statusMessage = "Choose what to recover and where to save it."
        openPendingImages()
    }

    func reloadPartitions() {
        guard let session else { return }
        let count = photorec_partition_count(session)
        var rows: [PartitionRow] = []
        for i in 0..<count {
            var info = photorec_partition_info_t()
            if photorec_partition_info(session, Int32(i), &info) == 0 {
                let flags = info.flags == 0 ? " " : String(UnicodeScalar(UInt8(bitPattern: info.flags)))
                rows.append(PartitionRow(
                    index: Int(i),
                    order: Int(info.order),
                    flags: flags,
                    typeName: stringFromCStringBuffer(info.type_name),
                    filesystem: stringFromCStringBuffer(info.filesystem),
                    label: stringFromCStringBuffer(info.label),
                    size: info.size_bytes,
                    offset: info.offset_bytes,
                    modeExt2: info.mode_ext2 != 0,
                    freeSpaceSupported: info.free_space_supported != 0
                ))
            }
        }
        partitions = rows
        if rows.isEmpty {
            selectedPartitionID = nil
            return
        }
        let preferred = Int(photorec_selected_partition_index(session))
        selectPartition(preferred >= 0 && preferred < rows.count ? preferred : 0)
    }

    func selectPartition(id: String?) {
        guard !isRecovering else { return }
        guard let id, let index = partitions.firstIndex(where: { $0.id == id }) else { return }
        // Table selection writes selectedPartitionID first; skip if this partition is already active.
        guard index != selectedPartitionIndex || selectedPartitionID != id else { return }
        selectPartition(index)
    }

    func selectPartition(_ index: Int) {
        guard let session, !isRecovering, index >= 0, index < partitions.count else { return }
        selectedPartitionIndex = index
        selectedPartitionID = partitions[index].id
        _ = photorec_select_partition(session, Int32(index))
        applyPartitionDefaults(partitions[index])
    }

    func openDiskImagePanel() {
        guard !isRecovering else { return }
        if let url = PhotoRecPanels.chooseDiskImage() {
            addDiskImage(url: url)
        }
    }

    func chooseDestinationPanel() {
        guard !isRecovering else { return }
        if let url = PhotoRecPanels.chooseDestination() {
            destinationURL = url
            if pendingResume {
                confirmResumeSession()
            }
        }
    }

    func chooseRetryDestinationPanel() {
        if let url = PhotoRecPanels.chooseDestination(message: destinationRetryMessage) {
            continueAfterDestinationRetry(url: url)
        } else {
            showDestinationRetry = true
        }
    }

    func revealLog() {
        let url = URL(fileURLWithPath: logPath)
        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            NSWorkspace.shared.open(url.deletingLastPathComponent())
        }
    }

    func revealRecoveredFiles() {
        guard let recoveredFolderURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([recoveredFolderURL])
    }

    func openFullDiskAccessSettings() {
        let candidates = [
            "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles",
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_AllFiles"
        ]
        for candidate in candidates {
            if let url = URL(string: candidate), NSWorkspace.shared.open(url) {
                return
            }
        }
    }

    func reportDropFailure(_ message: String) {
        statusMessage = message
    }

    func addDiskImage(url: URL) {
        guard !isRecovering else { return }
        guard let session, !isRefreshing else {
            pendingImages.append(url)
            return
        }
        if let existing = disks.firstIndex(where: { $0.device == url.path }) {
            selectDisk(existing)
            return
        }
        isRefreshing = true
        statusMessage = "Opening \(url.lastPathComponent)\u{2026}"
        let path = url.path
        Task { @MainActor in
            let added = await Task.detached(priority: .userInitiated) {
                path.withCString { photorec_add_disk_image(session, $0) }
            }.value
            isRefreshing = false
            if added == 0 {
                let selected = Int(photorec_selected_disk_index(session))
                await reloadDiskList(preferredIndex: selected >= 0 ? selected : max(disks.count, 0))
            } else {
                statusMessage = "Could not open disk image \(url.lastPathComponent)."
            }
            openPendingImages()
        }
    }

    func reloadFormats() {
        guard let session else { return }
        let count = photorec_file_format_count(session)
        var rows: [FormatRow] = []
        for i in 0..<count {
            var info = photorec_file_format_t()
            if photorec_file_format_info(session, Int32(i), &info) == 0 {
                rows.append(FormatRow(
                    id: Int(i),
                    extensionName: stringFromCStringBuffer(info.extension),
                    description: stringFromCStringBuffer(info.description),
                    enabled: info.enabled != 0,
                    enableByDefault: info.enable_by_default != 0
                ))
            }
        }
        formats = rows
        formatsRevision += 1
    }

    func formats(matching query: String) -> [FormatRow] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return formats }
        return formats.filter {
            $0.extensionName.localizedStandardContains(trimmed) ||
            $0.description.localizedStandardContains(trimmed)
        }
    }

    func setFormatEnabled(_ index: Int, _ enabled: Bool) {
        guard let session, !isRecovering, formats.indices.contains(index) else { return }
        _ = photorec_file_format_set_enabled(session, Int32(index), enabled ? 1 : 0)
        formats[index].enabled = enabled
    }

    func clearFormats() {
        guard let session, !isRecovering else { return }
        photorec_file_formats_clear(session)
        reloadFormats()
    }

    func restoreDefaultFormats() {
        guard let session, !isRecovering else { return }
        photorec_file_formats_restore_defaults(session)
        reloadFormats()
    }

    func saveFormats() {
        guard let session else { return }
        _ = photorec_file_formats_save(session)
    }

    /// Enables just the format families the filter needs. Returns false, with a
    /// message, if an extension is not one GhostDisk can recover.
    private func applyTypeFilter() -> Bool {
        guard let session else { return false }
        let ignored = ignoredExtensions
        photorec_set_ignore_extensions(session, ignored.sorted().joined(separator: ","))
        let requested = FileTypeFilter.parse(keepExtensions)
        let wanted = requested.filter { !ignored.contains($0) }
        if requested.isEmpty {
            photorec_set_keep_extensions(session, nil)
            return true
        }
        guard !wanted.isEmpty else {
            statusMessage = "Every file type you chose to keep is also ignored."
            return false
        }
        if formats.isEmpty {
            reloadFormats()
        }
        let known = Set(formats.map(\.extensionName))
        let unknown = wanted.filter { !known.contains(FileTypeFilter.family(of: $0)) }
        guard unknown.isEmpty else {
            statusMessage = "GhostDisk cannot recover: \(unknown.joined(separator: ", "))."
            return false
        }
        let families = Set(wanted.map(FileTypeFilter.family(of:)))
        formatsBeforeFilter = formats.map(\.enabled)
        for (index, format) in formats.enumerated() {
            _ = photorec_file_format_set_enabled(session, Int32(index), families.contains(format.extensionName) ? 1 : 0)
        }
        photorec_set_keep_extensions(session, wanted.joined(separator: ","))
        return true
    }

    /// Puts the File Formats selection back after a filtered recovery.
    private func removeTypeFilter() {
        guard let session else { return }
        photorec_set_keep_extensions(session, nil)
        photorec_set_ignore_extensions(session, nil)
        for (index, enabled) in (formatsBeforeFilter ?? []).enumerated() {
            _ = photorec_file_format_set_enabled(session, Int32(index), enabled ? 1 : 0)
        }
        formatsBeforeFilter = nil
    }

    /// Back to the scan settings. The recovered files stay on disk.
    func newScan() {
        guard !isRecovering else { return }
        isShowingResults = false
        recoveredFolderURL = nil
        recovered.clear()
        statusMessage = "Choose what to recover and where to save it."
    }

    func requestStartRecovery() {
        pendingResume = false
        guard destinationURL != nil, !partitions.isEmpty, !isRecovering, !isRefreshing else { return }
        resumeAfterConflict = false
        startUnlessOnSourceDisk(resume: false)
    }

    func confirmResumeSession() {
        showResumePrompt = false
        pendingResume = true
        Task { @MainActor in
            await applySavedSessionSelection()
            guard destinationURL != nil else {
                statusMessage = "Choose a destination folder, then resume the previous session."
                return
            }
            resumeAfterConflict = true
            startUnlessOnSourceDisk(resume: true)
        }
    }

    func confirmInternalDiskScan() {
        confirmInternalScan = false
        acceptedInternalScan = true
        startUnlessOnSourceDisk(resume: pendingInternalResume)
    }

    private func startUnlessOnSourceDisk(resume: Bool) {
        guard !isCheckingDestination, let dest = destinationURL,
              disks.indices.contains(selectedDiskIndex) else { return }
        let device = disks[selectedDiskIndex].device
        if DiskCatalog.isInternal(device) && !acceptedInternalScan {
            pendingInternalResume = resume
            confirmInternalScan = true
            return
        }
        acceptedInternalScan = false
        isCheckingDestination = true
        Task { @MainActor in
            // Asks diskutil, which can take seconds on a failing drive.
            let onSource = await Task.detached { SourceDisk.holds(dest, source: device) }.value
            isCheckingDestination = false
            guard selectedDevice == device, destinationURL == dest, !isRefreshing else {
                statusMessage = "The source or destination changed. Review your choices and start again."
                return
            }
            if onSource {
                confirmDestinationConflict = true
            } else {
                startRecovery(resume: resume)
            }
        }
    }

    func declineResumeSession() {
        guard let session else { return }
        photorec_discard_saved_session(session)
        showResumePrompt = false
        pendingResume = false
        statusMessage = "Previous session discarded."
    }

    func startRecovery(resume: Bool) {
        guard let session, let dest = destinationURL, !isRecovering else { return }
        confirmDestinationConflict = false
        guard applyTypeFilter() else { return }
        photorec_set_minimum_size(session, minimumBytes)
        photorec_set_scan_order(session, scanOrder == .random ? 1 : 0,
                                scanOrder == .position ? scanStartPercent / 100 : 0)
        isRecovering = true
        isPaused = false
        progress = 0
        findingOffset = true
        recoveredFolderURL = nil
        logLines = []
        recovered.clear()
        monitor.start()
        scanFolders = [RecoveredFolders(destination: dest)]
        let shouldGroup = groupByType
        statusMessage = resume ? "Resuming previous session…" : "Recovery running…"

        photorec_session_set_progress_callback(session, progressCallback, Unmanaged.passUnretained(self).toOpaque())

        let started = dest.path.withCString { path in
            photorec_start_recovery(session, path, modeExt2 ? 1 : 0, freeSpaceOnly ? 1 : 0, resume ? 1 : 0)
        }
        if started != 0 {
            removeTypeFilter()
            isRecovering = false
            findingOffset = false
            photorec_session_set_progress_callback(session, nil, nil)
            statusMessage = "Could not start recovery."
            return
        }

        isShowingResults = true
        phase = .scanning
        stopRequestedAt = nil
        pollTask?.cancel()
        pollTask = Task { @MainActor in
            var nextUpdate = ContinuousClock.now + .seconds(1)
            while photorec_is_running(session) != 0 {
                refreshLiveState()
                reportWaiting()
                monitor.tick()
                if ContinuousClock.now >= nextUpdate {
                    nextUpdate = .now + .seconds(1)
                    recovered.replace(with: await recoveredFiles(everything: false))
                    monitor.mark(recovered.files)
                }
                try? await Task.sleep(for: .milliseconds(400))
            }
            let waitSession = session
            // photorec_session_wait joins the worker thread and must not block the main actor.
            await Task.detached {
                photorec_session_wait(waitSession)
            }.value
            photorec_session_set_progress_callback(session, nil, nil)
            refreshLiveState()
            recovered.replace(with: await recoveredFiles(everything: true))
            monitor.mark(recovered.files)
            monitor.finish(completed: photorec_last_status(session) == 0)
            var groupedFolder: URL?
            if shouldGroup {
                statusMessage = "Sorting files into folders by type\u{2026}"
                let now = Date.now
                var files: [RecoveredFile] = []
                for folders in scanFolders {
                    if let grouped = await folders.groupByType(date: now) {
                        groupedFolder = grouped.folder
                        files += grouped.files
                    }
                }
                recovered.replace(with: files)
            }
            removeTypeFilter()
            isRecovering = false
            isPaused = false
            findingOffset = false
            showDestinationRetry = false
            stopRequestedAt = nil
            phase = switch photorec_last_status(session) {
            case 0: .finished
            case 1: .stopped
            default: .failed
            }
            statusMessage = phase == .stopped
                ? "The scan has stopped. Recovered files are kept."
                : Self.message(for: photorec_last_status(session))
            if photorec_last_status(session) == 0 {
                progress = 1
            }
            recoveredFolderURL = groupedFolder
                ?? (phase == .failed ? nil : Self.latestRecoveryFolder(in: destinationURL ?? dest))
        }
    }

    func confirmDestinationAndStart() {
        if resumeAfterConflict || pendingResume {
            startRecovery(resume: true)
        } else {
            startRecovery(resume: false)
        }
    }

    func stopRecovery() {
        guard let session else { return }
        if isPaused {
            photorec_continue_recovery(session, nil)
        }
        photorec_request_stop(session)
        noteStopRequested()
    }

    private func recoveredFiles(everything: Bool) async -> [RecoveredFile] {
        var files: [RecoveredFile] = []
        for folders in scanFolders {
            files += await folders.files(everything: everything)
        }
        return files
    }

    private func noteStopRequested() {
        stopRequestedAt = .now
        phase = .stopping
        statusMessage = "Stopping\u{2026}"
    }

    /// Says why a scan has not stopped yet, or that its drive has gone.
    private func reportWaiting() {
        let device = disks.indices.contains(selectedDiskIndex) ? disks[selectedDiskIndex].device : ""
        let isGone = !device.isEmpty && !FileManager.default.fileExists(atPath: device)
        if let stopRequestedAt {
            let seconds = Int(Date.now.timeIntervalSince(stopRequestedAt))
            if isGone {
                statusMessage = "Still stopping (\(seconds) s). The drive is no longer connected."
            } else if seconds >= 3 {
                statusMessage = "Still stopping (\(seconds) s). Waiting for the drive to answer its last read."
            }
        } else if isGone {
            statusMessage = "The drive is no longer connected. Click Stop."
        }
    }

    func continueAfterDestinationRetry(url: URL) {
        guard let session else { return }
        destinationURL = url
        scanFolders.append(RecoveredFolders(destination: url))
        showDestinationRetry = false
        isPaused = false
        _ = url.path.withCString { path in
            photorec_continue_recovery(session, path)
        }
        statusMessage = "Recovery running…"
    }

    func cancelDestinationRetry() {
        guard let session else { return }
        showDestinationRetry = false
        photorec_continue_recovery(session, nil)
        photorec_request_stop(session)
        noteStopRequested()
    }

    fileprivate func applyProgress(_ p: photorec_progress_t) {
        var map = [UInt8](repeating: 0, count: ScanMonitor.blockCount)
        photorec_scan_map(session, &map)
        monitor.record(offset: p.offset_bytes, partitionOffset: p.partition_offset_bytes,
                       size: p.partition_size_bytes, sectorSize: p.sector_size, pass: p.pass,
                       scanned: p.scanned_bytes, readBlocks: map.map { $0 != 0 })
        findingOffset = p.status == 0
        isPaused = p.paused != 0
        if findingOffset {
            progress = min(1, Double(p.files_recovered) / 10.0)
        } else if p.partition_size_bytes > 0 {
            progress = min(1, Double(p.scanned_bytes) / Double(p.partition_size_bytes))
        }
        if phase == .stopping {
            // Keep the stopping message.
        } else if isPaused {
            statusMessage = Self.message(for: photorec_last_status(session))
        } else if findingOffset {
            statusMessage = "Pass \(p.pass): detecting block size, \(p.files_recovered)/10 headers found."
        } else {
            statusMessage = "Pass \(p.pass): recovery running, \(p.files_recovered) files found."
        }
    }

    fileprivate func flushLog() {
        var lines = logLines
        for message in logBuffer.drain().suffix(200) {
            let trimmed = message.trimmingCharacters(in: .newlines)
            guard !trimmed.isEmpty else { continue }
            lines.append(LogLine(id: nextLogID, text: trimmed))
            nextLogID += 1
        }
        logLines = Array(lines.suffix(200))
    }

    private func refreshLiveState() {
        guard let session else { return }
        let paused = photorec_is_paused(session) != 0
        isPaused = paused
        if paused && !showDestinationRetry {
            destinationRetryMessage = Self.message(for: photorec_last_status(session))
            showDestinationRetry = true
        }
    }

    private func applyPartitionDefaults(_ partition: PartitionRow) {
        modeExt2 = partition.modeExt2
        freeSpaceSupported = partition.freeSpaceSupported
        freeSpaceOnly = partition.freeSpaceSupported
    }

    private func checkSavedSession() {
        guard let session, photorec_saved_session_available(session) != 0 else { return }
        var device = [CChar](repeating: 0, count: 512)
        var order: UInt32 = 0
        if photorec_saved_session_info(session, &device, 512, &order) == 0 {
            savedSessionDevice = String(cString: device)
            showResumePrompt = true
        }
    }

    private func applySavedSessionSelection() async {
        guard let session else { return }
        var device = [CChar](repeating: 0, count: 512)
        var order: UInt32 = 0
        guard photorec_saved_session_info(session, &device, 512, &order) == 0 else { return }
        let savedDevice = String(cString: device)
        if let diskIndex = disks.firstIndex(where: { $0.device == savedDevice }) {
            await loadDisk(diskIndex)
        }
        if let partitionIndex = partitions.firstIndex(where: { $0.order == Int(order) }) {
            selectPartition(partitionIndex)
        }
    }

    private func reloadDiskList(preferredIndex: Int, keeping previous: (device: String, serial: String)? = nil) async {
        guard let session else { return }
        let count = photorec_disk_count(session)
        var rows: [DiskRow] = []
        for i in 0..<max(count, 0) {
            var info = photorec_disk_info_t()
            if photorec_disk_info(session, Int32(i), &info) == 0 {
                rows.append(DiskRow(
                    index: Int(i),
                    title: stringFromCStringBuffer(info.description),
                    serial: stringFromCStringBuffer(info.serial),
                    device: stringFromCStringBuffer(info.device)
                ))
            }
        }
        disks = rows
        if rows.isEmpty {
            partitions = []
            selectedDiskID = nil
            selectedPartitionID = nil
            return
        }
        let kept = previous.flatMap { DiskCatalog.index(of: $0, in: rows.map { (device: $0.device, serial: $0.serial) }) }
        await loadDisk(kept ?? min(max(preferredIndex, 0), rows.count - 1))
    }

    private static func latestRecoveryFolder(in destination: URL) -> URL? {
        let keys: [URLResourceKey] = [.isDirectoryKey, .contentModificationDateKey]
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: destination,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles]
        ) else {
            return destination
        }
        let folders = items.filter { url in
            url.lastPathComponent.hasPrefix("recup_dir") &&
            ((try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false)
        }
        return folders.max { lhs, rhs in
            let left = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let right = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return left < right
        } ?? destination
    }

    private static func message(for status: Int32) -> String {
        switch status {
        case 0:
            return "Recovery finished."
        case 1:
            return "Recovery stopped."
        case 2:
            return "Could not write recovered files. Choose another destination folder."
        case 3:
            return "Not enough space on the destination. Free space or choose another folder."
        default:
            return "Recovery failed."
        }
    }
}

private func progressCallback(_ progress: UnsafePointer<photorec_progress_t>?, _ userdata: UnsafeMutableRawPointer?) {
    guard let progress, let userdata else { return }
    let snapshot = progress.pointee
    let model = Unmanaged<RecoveryModel>.fromOpaque(userdata).takeUnretainedValue()
    Task { @MainActor in
        model.applyProgress(snapshot)
    }
}

private func logCallback(_ message: UnsafePointer<CChar>?, _ userdata: UnsafeMutableRawPointer?) {
    guard let message, let userdata else { return }
    let model = Unmanaged<RecoveryModel>.fromOpaque(userdata).takeUnretainedValue()
    guard model.logBuffer.push(String(cString: message)) else { return }
    Task { @MainActor in
        try? await Task.sleep(for: .milliseconds(150))
        model.flushLog()
    }
}
