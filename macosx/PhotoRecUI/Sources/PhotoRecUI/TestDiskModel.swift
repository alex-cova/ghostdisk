import Foundation
import AppKit
import CPhotoRec

private func testdiskStringFromCStringBuffer<T>(_ value: T) -> String {
    withUnsafePointer(to: value) { ptr in
        String(cString: UnsafeRawPointer(ptr).assumingMemoryBound(to: CChar.self))
    }
}

@MainActor
@Observable
final class TestDiskModel {
    var disks: [TestDiskDiskRow] = []
    var partitions: [TestDiskPartitionRow] = []
    var files: [TestDiskFileRow] = [] {
        didSet { updateVisibleFiles() }
    }
    var superblocks: [TestDiskPartitionRow] = []
    var architectures: [TestDiskArchOption] = []
    var partTypes: [TestDiskPartTypeOption] = []
    var selectedDiskIndex = 0
    var selectedPartitionIndex = 0
    var selectedDiskID: String?
    var selectedPartitionID: String?
    var selectedArchIndex = 0
    var selectedFileIDs: Set<String> = []
    var selectedPartitionStatus = 0
    var selectedPartType = 0
    var includeDeleted = true
    /// Extended regular expression on file names; empty shows everything.
    var nameFilter = "" {
        didSet { updateVisibleFiles() }
    }
    private(set) var visibleFiles: [TestDiskFileRow] = []
    private(set) var isNameFilterValid = true
    var preview: PreviewState = .none
    var isPreviewing = false
    /// The partition whose files could not be listed, so it is not retried forever.
    var unreadableKey: String?
    var copiedCount = 0
    var copiedBytes: Int64 = 0
    @ObservationIgnored private var afterPreviewActions: [() -> Void] = []
    @ObservationIgnored private var previewFolder: URL?
    @ObservationIgnored private var previewOnSource: (device: String, value: Bool)?
    var dump = false
    var align = true
    var expert = false
    var cylinders = 0
    var heads = 0
    var sectors = 0
    var sectorSize = 512
    var isBusy = false
    var isSearching = false
    var foundSoFar: [FoundPartition] = []
    var searchProgress = 0.0
    var isRefreshing = false
    var showLog = true
    var showFiles = false
    var showAdvanced = false
    var confirmAction: TestDiskConfirmAction?
    var showWriteConfirm = false
    var pendingBootAction = ""
    var statusMessage = "Select a disk to analyse partitions."
    var currentDirectory = "/"
    var version = String(cString: testdisk_version_string())
    var releaseDate = String(cString: testdisk_date_string())
    var logPath = String(cString: testdisk_log_path())
    var logLines: [LogLine] = []
    var copiedFolderURL: URL?
    /// True while something is being written, so quitting would leave it incomplete.
    var isWriting = false
    var isImaging = false
    var isCopying = false
    var imageProgress = 0.0
    var showSourceConflict = false
    var showImageScope = false

    var selectedDisk: TestDiskDiskRow? {
        disks.first(where: { $0.id == selectedDiskID })
    }

    var selectedPartition: TestDiskPartitionRow? {
        partitions.first(where: { $0.id == selectedPartitionID })
    }

    /// True while a worker thread is using the engine. Nothing else may call into it:
    /// reloading disks or partitions would free memory the worker still reads.
    var isEngineBusy: Bool {
        isBusy || isSearching || isRefreshing || isPreviewing
    }

    /// Busy with something the user started. A preview is too brief to lock the window.
    var isWorking: Bool {
        isBusy || isSearching || isRefreshing
    }

    var canWrite: Bool {
        selectedDisk?.writable == true && !isWorking
    }

    var hasPartitionsToWrite: Bool {
        partitions.contains { $0.status != 0 }
    }

    /// Names the target, and for a table write lists what will be written.
    var confirmMessage: String {
        guard let confirmAction else { return "" }
        var lines = [confirmAction.message]
        if let device = selectedDevice, DiskCatalog.isInternal(device) {
            lines.insert("WARNING: this is your Mac's INTERNAL disk. A wrong write can stop the Mac from starting and lose everything on it.", at: 0)
        }
        if let disk = selectedDisk {
            lines.append("Disk: \(disk.title) (\(disk.device))")
        }
        if confirmAction == .writeTable {
            let kept = partitions.filter { $0.status != 0 }
            lines.append("\(kept.count) partitions will be written:")
            lines += kept.prefix(12).map { row in
                let size = Int64(row.size).formatted(.byteCount(style: .file))
                return "\(row.filesystem.isEmpty ? row.typeName : row.filesystem), \(size) \(row.label)"
            }
            if kept.count > 12 {
                lines.append("and \(kept.count - 12) more")
            }
        }
        if confirmAction == .bootRepair, let partition = selectedPartition {
            lines.append("Partition: \(partition.filesystem) \(partition.label)")
            lines.append("Action: \(pendingBootAction)")
        }
        return lines.joined(separator: "\n")
    }

    private var session: OpaquePointer?
    private var pollTask: Task<Void, Never>?
    private var nextLogID = 0
    @ObservationIgnored nonisolated let logBuffer = LogBuffer()
    @ObservationIgnored private var pendingSourceAction: (() -> Void)?
    @ObservationIgnored private var pendingImages: [URL] = []

    init() {
        loadArchitectures()
    }

    isolated deinit {
        pollTask?.cancel()
        destroySession()
    }

    /// The device or image path of the selected disk, to carry over to the other mode.
    var selectedDevice: String? {
        disks.first(where: { $0.id == selectedDiskID })?.device
    }

    /// Selects `device` again, opening it first if it is an image this engine has not seen.
    private func restoreSelection(_ device: String) {
        if let index = disks.firstIndex(where: { $0.device == device }) {
            if index != selectedDiskIndex {
                selectDisk(index)
            }
        } else if !device.hasPrefix("/dev/") {
            addDiskImage(url: URL(fileURLWithPath: device))
        }
    }

    func activateEngine(selecting device: String? = nil) {
        guard session == nil else { return }
        session = testdisk_session_create()
        logPath = String(cString: testdisk_log_path())
        if let session {
            testdisk_session_set_log_callback(session, testdiskLogCallback, Unmanaged.passUnretained(self).toOpaque())
        }
        Task { @MainActor in
            await refreshDisksAsync()
            if let device {
                restoreSelection(device)
            }
        }
    }

    /// Runs `action` once a preview read finishes. Returns false if none is running.
    func queued(_ action: @escaping () -> Void) -> Bool {
        guard isPreviewing else { return false }
        afterPreviewActions.append(action)
        return true
    }

    func deactivateEngine() {
        if queued({ [weak self] in self?.deactivateEngine() }) { return }
        guard !isEngineBusy else { return }
        pollTask?.cancel()
        destroySession()
        disks = []
        partitions = []
        files = []
        superblocks = []
        partTypes = []
        selectedDiskID = nil
        selectedPartitionID = nil
        clearPartitionViews()
        unreadableKey = nil
        previewOnSource = nil
    }

    func refreshDisks() {
        Task { @MainActor in
            await refreshDisksAsync()
        }
    }

    func refreshDisksAsync() async {
        guard let session, !isEngineBusy else { return }
        isRefreshing = true
        statusMessage = "Scanning disks…"
        let previous = disks.first { $0.id == selectedDiskID }.map { (device: $0.device, serial: $0.serial) }
        let diskSession = session
        let count = await Task.detached(priority: .userInitiated) {
            Int(testdisk_refresh_disks(diskSession))
        }.value
        isRefreshing = false
        if count < 0 {
            statusMessage = "Could not refresh disks while a search is running."
            return
        }
        reloadDiskList()
        if disks.isEmpty {
            partitions = []
            selectedDiskID = nil
            selectedPartitionID = nil
            statusMessage = "No disks detected. Grant Full Disk Access or add a disk image."
        } else {
            statusMessage = "Choose a disk, then browse its files."
        }
        // The engine comes back on the first disk, usually the internal one.
        if let previous,
           let index = DiskCatalog.index(of: previous, in: disks.map { (device: $0.device, serial: $0.serial) }),
           index != selectedDiskIndex {
            selectDisk(index)
        }
        openPendingImages()
    }

    func selectDisk(id: String?) {
        if queued({ [weak self] in self?.selectDisk(id: id) }) { return }
        guard !isEngineBusy else { return }
        guard let id, let index = disks.firstIndex(where: { $0.id == id }) else { return }
        guard index != selectedDiskIndex || selectedDiskID != id else { return }
        selectDisk(index)
    }

    func selectDisk(_ index: Int) {
        guard disks.indices.contains(index) else { return }
        // Set before the work starts so the sidebar's onChange sees no difference.
        selectedDiskIndex = index
        selectedDiskID = disks[index].id
        runEngine("Reading the disk\u{2026}") { session in
            testdisk_select_disk(session, Int32(index))
        } then: { model, result in
            model.showSelectedDisk()
            model.statusMessage = result < 0 ? "Could not read the partition table." : "Current partition structure loaded."
        }
    }

    /// Shows what the engine currently has selected, without reading the disk again.
    private func showSelectedDisk() {
        guard let session else { return }
        let index = Int(testdisk_selected_disk_index(session))
        guard disks.indices.contains(index) else { return }
        selectedDiskIndex = index
        selectedDiskID = disks[index].id
        selectedArchIndex = Int(testdisk_selected_arch_index(session))
        reloadGeometry()
        reloadPartitions()
    }

    /// Runs blocking engine work off the main thread. `isBusy` keeps everything else out.
    private func runEngine<T: Sendable>(
        _ message: String,
        writes: Bool = false,
        work: @escaping @Sendable (OpaquePointer) -> T,
        then finish: @escaping @MainActor (TestDiskModel, T) -> Void
    ) {
        guard let session, !isEngineBusy else { return }
        isBusy = true
        isWriting = writes
        statusMessage = message
        Task { @MainActor in
            let result = await Task.detached(priority: .userInitiated) {
                work(session)
            }.value
            isBusy = false
            isWriting = false
            finish(self, result)
            openPendingImages()
        }
    }

    private func openPendingImages() {
        guard session != nil, !isEngineBusy, !pendingImages.isEmpty else { return }
        addDiskImage(url: pendingImages.removeFirst())
    }

    func setArchitecture(_ index: Int) {
        // The picker also fires when the model sets it; do not read the disk again then.
        guard let session, index != Int(testdisk_selected_arch_index(session)) else { return }
        selectedArchIndex = index
        runEngine("Reading the partition table\u{2026}") { session in
            testdisk_set_arch(session, Int32(index))
        } then: { model, _ in
            model.reloadPartitions()
            model.statusMessage = "Partition table type updated."
        }
    }

    func analyse() {
        if queued({ [weak self] in self?.analyse() }) { return }
        runEngine("Analysing\u{2026}") { session in
            testdisk_analyse(session)
        } then: { model, _ in
            model.reloadPartitions()
            model.statusMessage = model.partitions.isEmpty ? "No partition found." : "Analyse found \(model.partitions.count) partitions."
        }
    }

    func backupPartitions() {
        guard let session, !isEngineBusy else { return }
        if testdisk_backup_partitions(session) == 0 {
            statusMessage = "Partition list saved to backup.log."
        } else {
            statusMessage = "Could not save the partition list."
        }
    }

    func selectPartition(id: String?) {
        if queued({ [weak self] in self?.selectPartition(id: id) }) { return }
        guard !isEngineBusy else { return }
        guard let id, let index = partitions.firstIndex(where: { $0.id == id }) else { return }
        guard index != selectedPartitionIndex || selectedPartitionID != id else { return }
        selectPartition(index)
    }

    func selectPartition(_ index: Int) {
        guard let session, !isEngineBusy, partitions.indices.contains(index) else { return }
        selectedPartitionIndex = index
        selectedPartitionID = partitions[index].id
        selectedPartitionStatus = partitions[index].status
        _ = testdisk_select_partition(session, Int32(index))
        clearPartitionViews()
        reloadPartTypes()
    }

    func setSelectedPartType(_ value: Int) {
        guard let session, !isEngineBusy, selectedPartition != nil else { return }
        // The picker binding has already stored `value`, so compare with the engine.
        guard Int(testdisk_get_part_type(session)) != value else { return }
        if testdisk_set_part_type(session, Int32(value)) == 0 {
            selectedPartType = value
            reloadPartitions()
            statusMessage = "Partition type updated. Write the partition table to save it."
        } else {
            statusMessage = "Could not change the partition type."
        }
    }

    func setSelectedPartitionStatus(_ status: Int) {
        guard let session, !isEngineBusy, partitions.indices.contains(selectedPartitionIndex) else { return }
        guard partitions[selectedPartitionIndex].status != status else { return }
        _ = testdisk_set_partition_status(session, Int32(selectedPartitionIndex), Int32(status))
        selectedPartitionStatus = status
        reloadPartitions()
    }

    func startSearch(deep: Bool) {
        if queued({ [weak self] in self?.startSearch(deep: deep) }) { return }
        guard let session, !isEngineBusy else { return }
        isSearching = true
        foundSoFar = []
        searchProgress = 0
        statusMessage = deep ? "Deeper Search running…" : "Quick Search running…"
        testdisk_session_set_progress_callback(session, testdiskProgressCallback, Unmanaged.passUnretained(self).toOpaque())
        if testdisk_start_search(session, deep ? 1 : 0) != 0 {
            isSearching = false
            testdisk_session_set_progress_callback(session, nil, nil)
            statusMessage = "Could not start the partition search."
            return
        }
        pollTask?.cancel()
        pollTask = Task { @MainActor in
            while testdisk_is_running(session) != 0 {
                reloadFoundSoFar()
                try? await Task.sleep(for: .milliseconds(400))
            }
            let waitSession = session
            await Task.detached {
                testdisk_session_wait(waitSession)
            }.value
            testdisk_session_set_progress_callback(session, nil, nil)
            isSearching = false
            reloadPartitions()
            let stopped = testdisk_last_status(session) == 1
            if testdisk_search_found(session) == 0 {
                statusMessage = stopped
                    ? "Search stopped before finding a partition. The table below is unchanged."
                    : "Search found no partitions. The table below is unchanged."
            } else if stopped {
                statusMessage = "Search stopped. \(partitions.count) partitions listed."
            } else {
                statusMessage = "Search finished. \(partitions.count) partitions listed."
            }
            openPendingImages()
        }
    }

    private func reloadFoundSoFar() {
        searchProgress = min(max(testdisk_search_progress(), 0), 1)
        let count = Int(testdisk_search_live_count())
        guard count > foundSoFar.count else { return }
        for i in foundSoFar.count..<count {
            var info = testdisk_partition_info_t()
            var fits: Int32 = 0
            guard testdisk_search_live_info(Int32(i), &info, &fits) == 0 else { return }
            foundSoFar.append(FoundPartition(
                id: i,
                filesystem: testdiskStringFromCStringBuffer(info.filesystem),
                label: testdiskStringFromCStringBuffer(info.label),
                size: info.size_bytes,
                offset: info.offset_bytes,
                fits: fits != 0))
        }
    }

    func stopSearch() {
        guard let session, isSearching else { return }
        testdisk_request_stop(session)
        statusMessage = "Stopping search…"
    }

    func requestWriteTable() {
        confirmAction = .writeTable
        showWriteConfirm = true
    }

    func requestWriteMBR() {
        confirmAction = .writeMBR
        showWriteConfirm = true
    }

    func requestDeleteTable() {
        confirmAction = .deleteTable
        showWriteConfirm = true
    }

    func requestBootRepair(_ action: String) {
        pendingBootAction = action
        confirmAction = .bootRepair
        showWriteConfirm = true
    }

    func confirmPendingAction() {
        let action = confirmAction
        confirmAction = nil
        showWriteConfirm = false
        switch action {
        case .writeTable:
            writePartitionTable()
        case .writeMBR:
            writeMBRCode()
        case .deleteTable:
            deletePartitionTable()
        case .bootRepair:
            runBootRepair(pendingBootAction)
        case nil:
            break
        }
    }

    func cancelPendingAction() {
        confirmAction = nil
        showWriteConfirm = false
        pendingBootAction = ""
    }

    func inspectBoot() {
        runBootRepair("dump", confirmWrite: false)
    }

    func applyGeometry() {
        guard let session, !isEngineBusy else { return }
        _ = testdisk_set_geometry(session, UInt32(cylinders), UInt32(heads), UInt32(sectors), UInt32(sectorSize))
        reloadGeometry()
        statusMessage = "Disk geometry updated."
    }

    func applyOptions() {
        guard let session, !isEngineBusy else { return }
        testdisk_set_options(session, dump ? 1 : 0, align ? 1 : 0, expert ? 1 : 0)
    }

    func findSuperblocks() {
        guard selectedPartition != nil else { return }
        runEngine("Searching for backup superblocks\u{2026}") { session in
            testdisk_find_superblock(session)
        } then: { model, count in
            model.reloadSuperblocks()
            model.statusMessage = count < 0 ? "Superblock search failed." : "Found \(model.superblocks.count) superblocks."
        }
    }

    func listFiles() {
        if queued({ [weak self] in self?.listFiles() }) { return }
        guard selectedPartition != nil else { return }
        let deleted: Int32 = includeDeleted ? 1 : 0
        runEngine("Reading files\u{2026}") { session in
            testdisk_list_files(session, deleted)
        } then: { model, result in
            if result < 0 {
                model.files = []
                model.showFiles = false
                model.unreadableKey = model.listingKey
                model.statusMessage = "Could not list files on this partition."
                return
            }
            model.reloadFiles()
            model.showFiles = true
            model.statusMessage = "Listed \(model.visibleFiles.count) items in \(model.currentDirectory)."
        }
    }

    func openFile(_ row: TestDiskFileRow) {
        if queued({ [weak self] in self?.openFile(row) }) { return }
        guard row.isDirectory else { return }
        runEngine("Reading files\u{2026}") { session in
            testdisk_enter_directory(session, Int32(row.index))
        } then: { model, _ in
            model.reloadFiles()
            model.statusMessage = "Listed \(model.visibleFiles.count) items in \(model.currentDirectory)."
        }
    }

    func leaveDirectory() {
        if queued({ [weak self] in self?.leaveDirectory() }) { return }
        runEngine("Reading files\u{2026}") { session in
            testdisk_leave_directory(session)
        } then: { model, _ in
            model.reloadFiles()
            model.statusMessage = "Listed \(model.visibleFiles.count) items in \(model.currentDirectory)."
        }
    }

    var listingKey: String {
        "\(selectedDiskID ?? "")|\(selectedPartitionID ?? "")"
    }

    /// Opens the selected partition's files without being asked.
    func listFilesIfNeeded() {
        guard !isEngineBusy, selectedPartition != nil, !showFiles, unreadableKey != listingKey else { return }
        listFiles()
    }

    var selectedRows: [TestDiskFileRow] {
        visibleFiles.filter { selectedFileIDs.contains($0.id) }
    }

    func recoverSelected() {
        let rows = selectedRows
        guard !isEngineBusy, !rows.isEmpty,
              let folder = PhotoRecPanels.chooseDestination(message: "Choose where to save the recovered files.") else { return }
        let indexes = rows.map { Int32($0.index) }
        let name = rows.count == 1 ? rows[0].name : "\(rows.count) items"
        unlessOnSourceDisk(folder) { [weak self] in
            self?.copy(to: folder, name: name) { session, path in
                var result: Int32 = 0
                for index in indexes {
                    let one = testdisk_copy_file(session, index, path)
                    if one == 1 { return 1 }
                    if one != 0 { result = one }
                }
                return result
            }
        }
    }

    /// Follows the copy counters while a copy runs.
    private func watchCopy() {
        var startFiles: UInt32 = 0
        var startBytes: UInt64 = 0
        testdisk_copy_progress(&startFiles, &startBytes)
        copiedCount = 0
        copiedBytes = 0
        pollTask?.cancel()
        pollTask = Task { @MainActor in
            while isCopying, !Task.isCancelled {
                var files: UInt32 = 0
                var bytes: UInt64 = 0
                testdisk_copy_progress(&files, &bytes)
                copiedCount = Int(files - startFiles)
                copiedBytes = Int64(bytes - startBytes)
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    func copyAllFiles() {
        guard !isEngineBusy,
              let folder = PhotoRecPanels.chooseDestination(message: "Choose a folder for copied files.") else { return }
        let name = "files from \(currentDirectory)"
        unlessOnSourceDisk(folder) { [weak self] in
            self?.copy(to: folder, name: name) { session, path in
                testdisk_copy_all(session, path)
            }
        }
    }

    /// Copies every matching file in this folder and the folders below it.
    func copyMatchingFiles() {
        guard !isEngineBusy, !nameFilter.isEmpty, isNameFilterValid,
              let folder = PhotoRecPanels.chooseDestination(message: "Choose a folder for matching files.") else { return }
        let pattern = nameFilter
        unlessOnSourceDisk(folder) { [weak self] in
            guard let self, !isEngineBusy else { return }
            let destination = folder.path
            isCopying = true
            watchCopy()
            runEngine("Copying matching files\u{2026}", writes: true) { session in
                testdisk_copy_matching(session, pattern, destination)
            } then: { model, result in
                model.isCopying = false
                if result > 0 {
                    model.copiedFolderURL = folder
                }
                model.statusMessage = switch result {
                case 0: "No file names matched."
                case 1...: "Copied \(result) matching files."
                case -3: "Copy stopped. Some files were not copied."
                default: "Could not copy every matching file."
                }
            }
        }
    }

    private func copy(
        to folder: URL, name: String,
        using operation: @escaping @Sendable (OpaquePointer, UnsafePointer<CChar>) -> Int32
    ) {
        let destination = folder.path
        guard !isEngineBusy else { return }
        isCopying = true
        watchCopy()
        runEngine("Copying \(name)\u{2026}", writes: true) { session in
            destination.withCString { operation(session, $0) }
        } then: { model, result in
            model.isCopying = false
            if result >= 0 {
                model.copiedFolderURL = folder
            }
            model.statusMessage = switch result {
            case 0: "Copied \(name)."
            case 1: "Copy stopped. Some files were not copied."
            default: "Could not copy all of \(name)."
            }
        }
    }

    /// Asks what to image when there is a partition to choose.
    func requestImage() {
        guard !isEngineBusy else { return }
        if selectedPartition == nil {
            createImage(wholeDisk: true)
        } else {
            showImageScope = true
        }
    }

    func createImage(wholeDisk: Bool) {
        guard !isEngineBusy, let url = PhotoRecPanels.chooseImageSave() else { return }
        unlessOnSourceDisk(url.deletingLastPathComponent()) { [weak self] in
            self?.writeImage(to: url, wholeDisk: wholeDisk)
        }
    }

    private func writeImage(to url: URL, wholeDisk: Bool) {
        guard let session, !isEngineBusy else { return }
        isImaging = true
        imageProgress = 0
        testdisk_session_set_progress_callback(session, testdiskProgressCallback, Unmanaged.passUnretained(self).toOpaque())
        let path = url.path
        runEngine("Writing disk image\u{2026}", writes: true) { session in
            path.withCString {
                wholeDisk ? testdisk_start_whole_disk_image(session, $0) : testdisk_start_image(session, $0)
            }
        } then: { model, result in
            model.isImaging = false
            testdisk_session_set_progress_callback(session, nil, nil)
            model.statusMessage = switch result {
            case 0: "Disk image written to \(url.lastPathComponent)."
            case 1: "Imaging stopped. The incomplete image was removed."
            default: "Could not write the disk image."
            }
        }
    }

    /// Stops a running copy or image.
    func stopOperation() {
        guard let session, isImaging || isCopying else { return }
        testdisk_request_stop(session)
        statusMessage = "Stopping\u{2026}"
    }

    private func unlessOnSourceDisk(_ folder: URL, perform action: @escaping () -> Void) {
        guard let device = selectedDisk?.device else { return action() }
        Task { @MainActor in
            // Asks diskutil, which can take seconds on a failing drive.
            let onSource = await Task.detached { SourceDisk.holds(folder, source: device) }.value
            if onSource {
                pendingSourceAction = action
                showSourceConflict = true
            } else {
                action()
            }
        }
    }

    func confirmSourceConflict() {
        let action = pendingSourceAction
        cancelSourceConflict()
        action?()
    }

    func cancelSourceConflict() {
        pendingSourceAction = nil
        showSourceConflict = false
    }

    fileprivate func applyImageProgress(done: UInt64, total: UInt64) {
        guard isImaging, total > 0 else { return }
        imageProgress = Double(done) / Double(total)
    }

    /// Shows the selected file. Small files load at once; large ones when asked.
    func previewSelection(loadLarge: Bool = false) async {
        guard selectedRows.count == 1, let row = selectedRows.first, !row.isDirectory else {
            clearPreview()
            return
        }
        guard !isEngineBusy, let device = selectedDisk?.device else { return }
        if row.size > PreviewState.largestSize {
            preview = .unavailable(row.id, "Too large to preview. Recover it to open it.")
            return
        }
        if row.size > PreviewState.automaticSize && !loadLarge {
            preview = .large(row.id, Int64(row.size))
            return
        }
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "PhotoRecPreview-\(UUID().uuidString)")
        if previewOnSource?.device != device {
            let value = await Task.detached {
                SourceDisk.holds(FileManager.default.temporaryDirectory, source: device)
            }.value
            previewOnSource = (device, value)
        }
        if previewOnSource?.value == true {
            preview = .unavailable(row.id, "Preview is off for this disk, because it would write onto the disk you are recovering.")
            return
        }
        // Things may have changed while waiting.
        guard !isEngineBusy, let session, selectedRows.first?.id == row.id else { return }
        clearPreview()
        preview = .loading(row.id)
        isPreviewing = true
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        previewFolder = folder
        let index = Int32(row.index)
        let path = folder.path
        let file = await Task.detached(priority: .userInitiated) { () -> URL? in
            guard path.withCString({ testdisk_extract_file(session, index, $0) }) == 0 else { return nil }
            let items = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey])
            while let item = items?.nextObject() as? URL {
                if (try? item.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
                    return item
                }
            }
            return nil
        }.value
        isPreviewing = false
        if let file {
            preview = .file(row.id, file)
        } else {
            preview = .unavailable(row.id, "This file could not be read. It may be damaged.")
        }
        let actions = afterPreviewActions
        afterPreviewActions = []
        actions.forEach { $0() }
        openPendingImages()
        if session == self.session, selectedRows.count == 1, selectedRows.first?.id != row.id {
            await previewSelection()
        }
    }

    func clearPreview() {
        preview = .none
        // A running read still writes into the folder.
        if !isPreviewing, let previewFolder {
            try? FileManager.default.removeItem(at: previewFolder)
            self.previewFolder = nil
        }
    }

    private func updateVisibleFiles() {
        isNameFilterValid = nameFilter.isEmpty || testdisk_name_matches(nameFilter, "") >= 0
        // Folders always show, so they can still be opened.
        // "._name" files are metadata macOS adds beside each file on FAT drives.
        let shown = files.filter { !$0.name.hasPrefix("._") }
        visibleFiles = nameFilter.isEmpty || !isNameFilterValid
            ? shown
            : shown.filter { $0.isDirectory || testdisk_name_matches(nameFilter, $0.name) == 1 }
    }

    func addDiskImage(url: URL) {
        // Several files can arrive at once; open them one after another.
        if isEngineBusy || session == nil {
            pendingImages.append(url)
            return
        }
        guard !isEngineBusy else { return }
        if let existing = disks.firstIndex(where: { $0.device == url.path }) {
            selectDisk(existing)
            return
        }
        let path = url.path
        runEngine("Opening \(url.lastPathComponent)\u{2026}") { session in
            path.withCString { testdisk_add_disk_image(session, $0) }
        } then: { model, result in
            if result >= 0 {
                model.reloadDiskList()
                model.statusMessage = "Disk image added."
            } else {
                model.statusMessage = "Could not open disk image \(url.lastPathComponent)."
            }
        }
    }

    func openDiskImagePanel() {
        guard !isEngineBusy else { return }
        if let url = PhotoRecPanels.chooseDiskImage() {
            addDiskImage(url: url)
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

    func revealCopiedFiles() {
        guard let copiedFolderURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([copiedFolderURL])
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

    private func writePartitionTable() {
        guard canWrite else {
            statusMessage = "The selected disk is not writable."
            return
        }
        runEngine("Writing the partition table\u{2026}", writes: true) { session in
            testdisk_write_partition_table(session)
        } then: { model, result in
            model.reloadPartitions()
            model.statusMessage = switch result {
            case 0: "Partition table written."
            case -4: "Nothing was written: every partition is marked Deleted."
            default: "Could not write the partition table."
            }
        }
    }

    private func writeMBRCode() {
        guard canWrite else {
            statusMessage = "The selected disk is not writable."
            return
        }
        runEngine("Writing MBR code\u{2026}", writes: true) { session in
            testdisk_write_mbr_code(session)
        } then: { model, result in
            model.statusMessage = result == 0 ? "MBR code written." : "Could not write MBR code."
        }
    }

    private func deletePartitionTable() {
        guard canWrite else {
            statusMessage = "The selected disk is not writable."
            return
        }
        runEngine("Clearing the partition table\u{2026}", writes: true) { session in
            testdisk_delete_partition_table(session)
        } then: { model, result in
            model.reloadPartitions()
            model.statusMessage = result == 0 ? "Partition table cleared." : "Could not clear the partition table."
        }
    }

    private func runBootRepair(_ action: String, confirmWrite: Bool = true) {
        guard selectedPartition != nil else { return }
        if confirmWrite && action != "dump" && action != "list" && !canWrite {
            statusMessage = "The selected disk is not writable."
            return
        }
        let message = action == "dump" ? "Inspecting boot sector\u{2026}" : "Running filesystem repair\u{2026}"
        runEngine(message, writes: action != "dump") { session in
            action.withCString { testdisk_boot_repair(session, $0) }
        } then: { model, result in
            model.statusMessage = switch result {
            case 0: "Boot operation finished. Check the log for details."
            case 1: "Nothing was changed. The action is not available for this partition, or there was nothing to repair."
            case -2: "Boot repair is not available for this filesystem."
            case -3: "A write to the disk failed. Check the log for details."
            default: "Boot operation failed."
            }
        }
    }

    private func destroySession() {
        if let session {
            testdisk_session_set_progress_callback(session, nil, nil)
            testdisk_session_set_log_callback(session, nil, nil)
            testdisk_request_stop(session)
            testdisk_session_wait(session)
            testdisk_session_destroy(session)
        }
        session = nil
    }

    private func loadArchitectures() {
        let count = Int(testdisk_arch_count())
        var rows: [TestDiskArchOption] = []
        for i in 0..<count {
            var buffer = [CChar](repeating: 0, count: 64)
            if testdisk_arch_name(Int32(i), &buffer, 64) == 0 {
                rows.append(TestDiskArchOption(id: i, name: String(cString: buffer)))
            }
        }
        architectures = rows
    }

    private func reloadDiskList() {
        guard let session else { return }
        let count = testdisk_disk_count(session)
        var rows: [TestDiskDiskRow] = []
        for i in 0..<max(count, 0) {
            var info = testdisk_disk_info_t()
            if testdisk_disk_info(session, Int32(i), &info) == 0 {
                rows.append(TestDiskDiskRow(
                    index: Int(i),
                    title: testdiskStringFromCStringBuffer(info.description),
                    serial: testdiskStringFromCStringBuffer(info.serial),
                    device: testdiskStringFromCStringBuffer(info.device),
                    size: info.size_bytes,
                    sectorSize: info.sector_size,
                    cylinders: info.cylinders,
                    heads: info.heads,
                    sectors: info.sectors,
                    writable: info.writable != 0,
                    archName: testdiskStringFromCStringBuffer(info.arch_name)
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
        showSelectedDisk()
    }

    private func reloadPartitions() {
        guard let session else { return }
        let count = testdisk_partition_count(session)
        var rows: [TestDiskPartitionRow] = []
        for i in 0..<count {
            var info = testdisk_partition_info_t()
            if testdisk_partition_info(session, Int32(i), &info) == 0 {
                let flags = info.flags == 0 ? " " : String(UnicodeScalar(UInt8(bitPattern: info.flags)))
                rows.append(TestDiskPartitionRow(
                    index: Int(i),
                    order: Int(info.order),
                    flags: flags,
                    typeName: testdiskStringFromCStringBuffer(info.type_name),
                    filesystem: testdiskStringFromCStringBuffer(info.filesystem),
                    label: testdiskStringFromCStringBuffer(info.label),
                    size: info.size_bytes,
                    offset: info.offset_bytes,
                    status: Int(info.status)
                ))
            }
        }
        partitions = rows
        if rows.isEmpty {
            selectedPartitionID = nil
            partTypes = []
            clearPartitionViews()
            return
        }
        let preferred = Int(testdisk_selected_partition_index(session))
        selectPartition(preferred >= 0 && preferred < rows.count ? preferred : 0)
    }

    private func clearPartitionViews() {
        files = []
        superblocks = []
        showFiles = false
        selectedFileIDs = []
        clearPreview()
        currentDirectory = "/"
    }

    private func reloadPartTypes() {
        guard let session else { return }
        let count = Int(testdisk_part_type_count(session))
        var rows: [TestDiskPartTypeOption] = []
        for i in 0..<max(count, 0) {
            var value: Int32 = 0
            var buffer = [CChar](repeating: 0, count: 128)
            if testdisk_part_type_info(session, Int32(i), &value, &buffer, 128) == 0 {
                rows.append(TestDiskPartTypeOption(
                    id: i,
                    value: Int(value),
                    name: String(cString: buffer)
                ))
            }
        }
        partTypes = rows
        selectedPartType = Int(testdisk_get_part_type(session))
    }

    private func reloadFiles() {
        guard let session else { return }
        currentDirectory = String(cString: testdisk_current_directory(session))
        let count = testdisk_file_count(session)
        var rows: [TestDiskFileRow] = []
        for i in 0..<count {
            var info = testdisk_file_info_t()
            if testdisk_file_info(session, Int32(i), &info) == 0 {
                rows.append(TestDiskFileRow(
                    index: Int(i),
                    name: testdiskStringFromCStringBuffer(info.name),
                    size: info.size_bytes,
                    inode: info.inode,
                    isDirectory: info.is_dir != 0,
                    isDeleted: info.is_deleted != 0
                ))
            }
        }
        clearPreview()
        selectedFileIDs = []
        files = rows
    }

    private func reloadSuperblocks() {
        guard let session else { return }
        let count = testdisk_superblock_count(session)
        var rows: [TestDiskPartitionRow] = []
        for i in 0..<count {
            var info = testdisk_partition_info_t()
            if testdisk_superblock_info(session, Int32(i), &info) == 0 {
                rows.append(TestDiskPartitionRow(
                    index: Int(i),
                    order: Int(info.order),
                    flags: " ",
                    typeName: testdiskStringFromCStringBuffer(info.type_name),
                    filesystem: testdiskStringFromCStringBuffer(info.filesystem),
                    label: testdiskStringFromCStringBuffer(info.label),
                    size: info.size_bytes,
                    offset: info.offset_bytes,
                    status: Int(info.status)
                ))
            }
        }
        superblocks = rows
    }

    private func reloadGeometry() {
        guard let session else { return }
        var info = testdisk_disk_info_t()
        if testdisk_disk_info(session, Int32(selectedDiskIndex), &info) == 0 {
            cylinders = Int(info.cylinders)
            heads = Int(info.heads)
            sectors = Int(info.sectors)
            sectorSize = Int(info.sector_size)
        }
        var dumpValue: Int32 = 0
        var alignValue: Int32 = 1
        var expertValue: Int32 = 0
        testdisk_get_options(session, &dumpValue, &alignValue, &expertValue)
        dump = dumpValue != 0
        align = alignValue != 0
        expert = expertValue != 0
    }
}

private func testdiskProgressCallback(_ progress: UnsafePointer<testdisk_progress_t>?, _ userdata: UnsafeMutableRawPointer?) {
    guard let progress, let userdata else { return }
    let snapshot = progress.pointee
    let model = Unmanaged<TestDiskModel>.fromOpaque(userdata).takeUnretainedValue()
    Task { @MainActor in
        model.applyImageProgress(done: snapshot.offset_bytes, total: snapshot.disk_size_bytes)
    }
}

private func testdiskLogCallback(_ message: UnsafePointer<CChar>?, _ userdata: UnsafeMutableRawPointer?) {
    guard let message, let userdata else { return }
    let model = Unmanaged<TestDiskModel>.fromOpaque(userdata).takeUnretainedValue()
    guard model.logBuffer.push(String(cString: message)) else { return }
    Task { @MainActor in
        try? await Task.sleep(for: .milliseconds(150))
        model.flushLog()
    }
}
