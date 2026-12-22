import AppKit
import SwiftUI

struct DiskSidebarView: View {
    let screen: AppScreen
    @Environment(RecoveryModel.self) private var recovery
    @Environment(TestDiskModel.self) private var testdisk
    @State private var selection: String?
    @State private var locked: [SidebarDisk] = []
    @State private var diskToUnlock: SidebarDisk?
    @State private var unlockError: String?
    @State private var refreshCount = 0
    @Binding var info: [String: DiskDescription]
    @State private var isConfirming = false
    @State private var isShowingError = false

    var body: some View {
        List(selection: $selection) {
            ForEach(DiskKind.allCases) { kind in
                if disks.contains(where: { (info[$0.device]?.kind ?? .external) == kind }) {
                    DiskSectionView(kind: kind, disks: disks, info: info)
                }
            }
            if !locked.isEmpty {
                Section("Needs Permission") {
                    ForEach(locked) { disk in
                        DiskSidebarRow(disk: disk, info: info[disk.device]) {
                            diskToUnlock = disk
                            isConfirming = true
                        }
                        .selectionDisabled()
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .environment(\.defaultMinListRowHeight, 48)
        .task(id: "\(isScanning) \(refreshCount)") {
            locked = await Task.detached { DiskAccess.unreadableExternalDisks() }.value
        }
        .task(id: (disks + locked).map(\.device)) {
            let devices = (disks + locked).map(\.device)
            let descriptions = await Task.detached { DiskCatalog.describe(devices) }.value
            if !Task.isCancelled { info = descriptions }
        }
        .confirmationDialog("Make \(diskToUnlock?.name ?? "this disk") readable?",
                            isPresented: $isConfirming, presenting: diskToUnlock) { disk in
            Button("Make Readable") { unlock(disk) }
        } message: { _ in
            Text("Every user and app on this Mac will be able to read everything on the disk until you unplug it or restart. Nothing on the disk is changed.")
        }
        .alert("Could Not Make the Disk Readable", isPresented: $isShowingError) {
            Button("Copy Terminal Command", action: copyCommand)
            Button("Open Full Disk Access", action: openFullDiskAccess)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(unlockError ?? "")
        }
        .overlay {
            if disks.isEmpty && locked.isEmpty {
                if isScanning {
                    ProgressView("Looking for disks\u{2026}")
                } else {
                    ContentUnavailableView {
                        Label("No Disks", systemImage: "externaldrive")
                    } description: {
                        Text("Connect a drive, or open a disk image.")
                    } actions: {
                        Button("Full Disk Access\u{2026}", action: openFullDiskAccess)
                    }
                }
            }
        }
        .disabled(isLocked)
        .safeAreaInset(edge: .bottom) {
            HStack {
                Button("Open Image\u{2026}", systemImage: "plus", action: openImage)
                Spacer()
                Button("Refresh", systemImage: "arrow.clockwise", action: refresh)
                    .labelStyle(.iconOnly)
                    .help("Refresh disks")
            }
            .buttonStyle(.glass)
            .controlSize(.large)
            .padding(PhotoRecDesign.sectionSpacing)
            .disabled(isLocked || isScanning)
        }
        .onChange(of: selection) { _, id in select(id) }
        .onChange(of: modelSelection, initial: true) { _, id in selection = id }
    }

    private var disks: [SidebarDisk] {
        let rows = screen.usesTestDisk
            ? testdisk.disks.map {
                SidebarDisk(id: $0.id, device: $0.device, name: $0.shortTitle, size: $0.sizeSummary,
                            serial: $0.serial, isReadOnly: !$0.writable)
            }
            : recovery.disks.map {
                SidebarDisk(id: $0.id, device: $0.device, name: $0.shortTitle, size: $0.sizeSummary,
                            serial: $0.serial, isReadOnly: false)
            }
        return DiskIdentity.withoutRawDuplicates(rows, device: \.device)
    }

    private var modelSelection: String? {
        screen.usesTestDisk ? testdisk.selectedDiskID : recovery.selectedDiskID
    }

    private var isScanning: Bool {
        screen.usesTestDisk ? testdisk.isRefreshing : recovery.isRefreshing
    }

    private var isLocked: Bool {
        screen.usesTestDisk ? testdisk.isWorking : recovery.isRecovering || recovery.isRefreshing
    }

    private func select(_ id: String?) {
        guard id != modelSelection else { return }
        if screen.usesTestDisk {
            testdisk.selectDisk(id: id)
        } else {
            recovery.selectDisk(id: id)
        }
    }

    private func openImage() {
        if screen.usesTestDisk {
            testdisk.openDiskImagePanel()
        } else {
            recovery.openDiskImagePanel()
        }
    }

    private func unlock(_ disk: SidebarDisk) {
        Task {
            if let error = await DiskAccess.makeReadable(disk.device) {
                unlockError = error
                isShowingError = true
            } else {
                refresh()
            }
        }
    }

    private func copyCommand() {
        guard let diskToUnlock else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(DiskAccess.terminalCommand(for: diskToUnlock.device), forType: .string)
    }

    private func refresh() {
        refreshCount += 1
        if screen.usesTestDisk {
            testdisk.refreshDisks()
        } else {
            recovery.refreshDisks()
        }
    }

    private func openFullDiskAccess() {
        recovery.openFullDiskAccessSettings()
    }
}
