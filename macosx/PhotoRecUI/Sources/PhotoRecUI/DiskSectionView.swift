import SwiftUI

/// One group of the sidebar, with APFS containers folded under their disk.
struct DiskSectionView: View {
    let kind: DiskKind
    let disks: [SidebarDisk]
    let info: [String: DiskDescription]

    var body: some View {
        Section {
            ForEach(topLevel) { disk in
                let children = containers(on: disk)
                if children.isEmpty {
                    DiskSidebarRow(disk: disk, info: info[disk.device]).tag(disk.id)
                } else {
                    DisclosureGroup {
                        ForEach(children) { child in
                            DiskSidebarRow(disk: child, info: info[child.device]).tag(child.id)
                        }
                    } label: {
                        DiskSidebarRow(disk: disk, info: info[disk.device])
                    }
                    .tag(disk.id)
                }
            }
        } header: {
            if kind == .internalDisk {
                Label("Internal", systemImage: "exclamationmark.triangle")
            } else {
                Text(kind.title)
            }
        }
    }

    /// Disks of this kind, and containers whose own disk is not listed.
    private var topLevel: [SidebarDisk] {
        let listed = Set(disks.compactMap { info[$0.device]?.bsdName })
        return disks.filter { disk in
            guard (info[disk.device]?.kind ?? .external) == kind else { return false }
            guard let parent = info[disk.device]?.parent else { return true }
            return !listed.contains(parent)
        }
    }

    private func containers(on disk: SidebarDisk) -> [SidebarDisk] {
        guard let bsdName = info[disk.device]?.bsdName, !bsdName.isEmpty else { return [] }
        return disks.filter { info[$0.device]?.parent == bsdName }
    }
}
