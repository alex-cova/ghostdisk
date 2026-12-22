import SwiftUI

struct DiskPrompt: View {
    let screen: AppScreen
    @Environment(RecoveryModel.self) private var recovery
    @Environment(TestDiskModel.self) private var testdisk

    var body: some View {
        if screen.usesTestDisk ? testdisk.isRefreshing : recovery.isRefreshing {
            ProgressView("Looking for disks…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(alignment: .leading, spacing: 18) {
                Image(systemName: "externaldrive.badge.plus")
                    .resizable()
                    .scaledToFit()
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.tint)
                    .frame(width: 64, height: 64)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 8) {
                    Text("Choose a source disk")
                        .font(.largeTitle.bold())
                    Text("Select a drive in the sidebar or drop a disk image here.")
                        .font(.title3)
                    Text(guidance)
                        .foregroundStyle(.secondary)
                }
                Button("Open Disk Image…") {
                    if screen.usesTestDisk {
                        testdisk.openDiskImagePanel()
                    } else {
                        recovery.openDiskImagePanel()
                    }
                }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                .disabled(screen.usesTestDisk ? testdisk.isEngineBusy : recovery.isRecovering)
            }
            .frame(maxWidth: 440, alignment: .leading)
            .padding(32)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var guidance: LocalizedStringKey {
        switch screen {
        case .scan: "A scan finds files by their contents. Original names and folders won’t be preserved."
        case .browse: "Browse readable folders to recover files with their original names."
        case .repair: "Repair can change the partition table. Recover important files first."
        }
    }
}
