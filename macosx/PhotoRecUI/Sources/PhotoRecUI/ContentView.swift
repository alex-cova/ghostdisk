import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @Environment(RecoveryModel.self) private var recovery
    @Environment(TestDiskModel.self) private var testdisk
    @Binding var screen: AppScreen
    @AppStorage("showPreview") private var showPreview = true
    @State private var diskInfo: [String: DiskDescription] = [:]
    @State private var isDropTargeted = false

    var body: some View {
        @Bindable var recovery = recovery
        @Bindable var testdisk = testdisk
        NavigationSplitView {
            DiskSidebarView(screen: screen, info: $diskInfo)
                .navigationSplitViewColumnWidth(min: 220, ideal: PhotoRecDesign.sidebarWidth, max: 360)
        } detail: {
            VStack(spacing: 0) {
                if isInternalSelected {
                    InternalDiskBanner()
                }
                switch screen {
                case .browse: BrowseView { screen = .scan }
                case .scan: ScanView(source: recovery.selectedDevice.flatMap { diskInfo[$0] })
                case .repair: RepairView { screen = .browse }
                }
            }
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Picker("Screen", selection: $screen) {
                        ForEach(AppScreen.allCases) { item in
                            Text(item.title).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .disabled(recovery.isRecovering || recovery.isRefreshing || testdisk.isWorking)
                }
                if hasPreview {
                    ToolbarItem(placement: .primaryAction) {
                        Button(showPreview ? "Hide Preview" : "Show Preview", systemImage: "sidebar.right") {
                            showPreview.toggle()
                        }
                        .keyboardShortcut("p", modifiers: [.command, .option])
                        .help(showPreview ? "Hide the preview (\u{2325}\u{2318}P)" : "Show the preview (\u{2325}\u{2318}P)")
                    }
                }
            }
        }
        .disabled(recovery.isCheckingDestination)
        .alert("Scan your Mac's internal disk?", isPresented: $recovery.confirmInternalScan) {
            Button("Cancel", role: .cancel) {}
            Button("Scan Internal Disk", role: .destructive) { recovery.confirmInternalDiskScan() }
        } message: {
            Text("The Mac keeps writing to this disk while you scan, and recovered files saved on it can destroy the files you are looking for. Choose a destination on another drive.")
        }
        .alert("Destination is on the source disk", isPresented: $recovery.confirmDestinationConflict) {
            Button("Cancel", role: .cancel, action: cancelDestinationConflict)
            Button("Recover Anyway", role: .destructive, action: confirmDestinationAndStart)
        } message: {
            Text("Writing recovered files onto the disk being recovered can overwrite lost data. Choose a folder on a different disk if you can.")
        }
        .alert("Continue previous session?", isPresented: $recovery.showResumePrompt) {
            Button("Discard", role: .destructive, action: declineResumeSession)
            Button("Continue", action: confirmResumeSession)
        } message: {
            Text("A previous recovery of \(recovery.savedSessionDevice) can be resumed from photorec.ses.")
        }
        .alert("Choose another destination", isPresented: $recovery.showDestinationRetry) {
            Button("Cancel", role: .cancel, action: cancelDestinationRetry)
            Button("Choose Folder…", action: pickRetryDestination)
        } message: {
            Text(recovery.destinationRetryMessage)
        }
        .alert(writeTitle, isPresented: $testdisk.showWriteConfirm) {
            Button("Cancel", role: .cancel, action: cancelTestDiskWrite)
            Button("Write", role: .destructive, action: confirmTestDiskWrite)
        } message: {
            Text(testdisk.confirmMessage)
        }
        .alert("Destination is on the source disk", isPresented: $testdisk.showSourceConflict) {
            Button("Cancel", role: .cancel) { testdisk.cancelSourceConflict() }
            Button("Write Anyway", role: .destructive) { testdisk.confirmSourceConflict() }
        } message: {
            Text("Writing onto the disk being read can overwrite lost data. Choose a folder on a different disk if you can.")
        }
        .sheet(isPresented: $recovery.showFormats) {
            FileFormatsView()
        }
        .sheet(isPresented: $recovery.showAbout) {
            AboutView()
        }
        .navigationTitle("GhostDisk")
        .navigationSubtitle(screen.subtitle)
        .task { activate(screen) }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted, perform: handleDrop)
        .overlay {
            if isDropTargeted {
                DropTargetHighlight()
            }
        }
        .onChange(of: screen) { old, new in
            // Browse and Repair share one engine, so moving between them reloads nothing.
            if old.usesTestDisk != new.usesTestDisk {
                switchEngine(to: new)
            }
        }
    }

    private var writeTitle: String {
        let title = testdisk.confirmAction?.title ?? "Confirm write"
        return isInternalSelected ? "INTERNAL DISK: \(title)" : title
    }

    private var isInternalSelected: Bool {
        let device = screen.usesTestDisk ? testdisk.selectedDevice : recovery.selectedDevice
        return device.map(DiskCatalog.isInternal) ?? false
    }

    /// The screens that list files have a preview beside them.
    private var hasPreview: Bool {
        switch screen {
        case .browse: testdisk.showFiles && !testdisk.isSearching
        case .scan: recovery.isShowingResults
        case .repair: false
        }
    }

    private func activate(_ screen: AppScreen) {
        if screen.usesTestDisk {
            testdisk.activateEngine()
        } else {
            recovery.activateEngine()
        }
    }

    private func switchEngine(to new: AppScreen) {
        if new.usesTestDisk {
            let device = recovery.selectedDevice
            recovery.deactivateEngine()
            testdisk.activateEngine(selecting: device)
        } else {
            // A preview may still be reading; switch once it is done.
            if testdisk.queued({ switchEngine(to: new) }) { return }
            let device = testdisk.selectedDevice
            testdisk.deactivateEngine()
            recovery.activateEngine(selecting: device)
        }
    }

    private func cancelDestinationConflict() {}

    private func confirmDestinationAndStart() {
        recovery.confirmDestinationAndStart()
    }

    private func declineResumeSession() {
        recovery.declineResumeSession()
    }

    private func confirmResumeSession() {
        recovery.confirmResumeSession()
    }

    private func cancelDestinationRetry() {
        recovery.cancelDestinationRetry()
    }

    private func pickRetryDestination() {
        recovery.chooseRetryDestinationPanel()
    }

    private func cancelTestDiskWrite() {
        testdisk.cancelPendingAction()
    }

    private func confirmTestDiskWrite() {
        testdisk.confirmPendingAction()
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard !recovery.isRecovering, !recovery.isCheckingDestination, !testdisk.isEngineBusy else { return false }
        var accepted = false
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            accepted = true
            _ = provider.loadObject(ofClass: URL.self) { url, error in
                Task { @MainActor in
                    guard let url, url.isFileURL else {
                        let message = error?.localizedDescription ?? "Could not read the dropped file."
                        if screen.usesTestDisk {
                            testdisk.reportDropFailure(message)
                        } else {
                            recovery.reportDropFailure(message)
                        }
                        return
                    }
                    if screen.usesTestDisk {
                        testdisk.addDiskImage(url: url)
                    } else {
                        recovery.addDiskImage(url: url)
                    }
                }
            }
        }
        return accepted
    }
}

#Preview {
    ContentView(screen: .constant(.browse))
        .environment(RecoveryModel())
        .environment(TestDiskModel())
        .frame(minWidth: PhotoRecDesign.windowMinWidth, minHeight: PhotoRecDesign.windowMinHeight)
}
