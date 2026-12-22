import SwiftUI

struct RepairActionsSection: View {
    @Environment(TestDiskModel.self) private var model
    let openBrowse: () -> Void

    var body: some View {
        @Bindable var model = model
        Section {
            LabeledContent("Files on this partition") {
                Button("List Files") {
                    // Try again even if reading it failed before.
                    model.unreadableKey = nil
                    openBrowse()
                }
                .disabled(model.selectedPartition == nil)
            }
            LabeledContent("Disk image") {
                Button("Create\u{2026}") { model.requestImage() }
                    .disabled(model.selectedDisk == nil)
                    .confirmationDialog("What should the image contain?", isPresented: $model.showImageScope) {
                        Button("Whole Disk") { model.createImage(wholeDisk: true) }
                        Button("Selected Partition") { model.createImage(wholeDisk: false) }
                        Button("Cancel", role: .cancel) {}
                    }
            }
            LabeledContent("Partition table") {
                Button("Write\u{2026}") { model.requestWriteTable() }
                    .disabled(!model.canWrite || !model.hasPartitionsToWrite)
                Menu("More") {
                    Button("Write MBR Code\u{2026}") { model.requestWriteMBR() }
                    Button("Delete Partition Table\u{2026}", role: .destructive) { model.requestDeleteTable() }
                }
                .fixedSize()
                .disabled(!model.canWrite)
            }
            LabeledContent("Boot sector") {
                Button("Inspect") { model.inspectBoot() }
                Menu("Repair") {
                    Button("Restore From Backup Copy\u{2026}") { model.requestBootRepair(command("backup")) }
                    Button("Update Backup Copy\u{2026}") { model.requestBootRepair(command("original")) }
                    Button("Rebuild\u{2026}") { model.requestBootRepair("rebuildbs") }
                    Divider()
                    Button("Repair FAT\u{2026}") { model.requestBootRepair("repairfat") }
                    Button("Repair MFT\u{2026}") { model.requestBootRepair("repairmft") }
                    Button("Initialize Root Folder\u{2026}") { model.requestBootRepair("initroot") }
                    Divider()
                    Button("Find Backup Superblocks") { model.findSuperblocks() }
                }
                .fixedSize()
            }
            .disabled(model.selectedPartition == nil)
            ForEach(model.superblocks) { block in
                LabeledContent("Superblock, \(block.filesystem)") {
                    Text("at \(Int64(block.offset), format: .byteCount(style: .file))")
                }
            }
        } header: {
            Text("Actions")
        } footer: {
            Label(footer, systemImage: model.selectedDisk?.writable == false ? "lock" : "exclamationmark.triangle")
        }
        .disabled(model.isWorking)
    }

    private var footer: String {
        model.selectedDisk?.writable == false
            ? "This disk is read only, so nothing can be written to it."
            : "Writing changes the disk. Recover your files first."
    }

    private func command(_ source: String) -> String {
        let fs = model.selectedPartition?.filesystem.lowercased() ?? ""
        if fs.contains("ntfs") { return source + "ntfs" }
        if fs.contains("exfat") { return source + "exFAT" }
        if fs.contains("hfs") { return source + "hfsp" }
        return source + "fat"
    }
}
