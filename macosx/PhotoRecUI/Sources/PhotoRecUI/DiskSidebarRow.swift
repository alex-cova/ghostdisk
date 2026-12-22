import SwiftUI

struct DiskSidebarRow: View {
    let disk: SidebarDisk
    let info: DiskDescription?

    var requestAccess: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: info?.kind.symbol ?? "externaldrive")
                .font(.title3)
                .symbolRenderingMode(.hierarchical)
                .frame(width: 22, height: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(info?.name ?? disk.name)
                        .font(.body.weight(.medium))
                        .truncationMode(.middle)
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                .accessibilityElement(children: .combine)
                if let requestAccess {
                    Button("Make Readable…", systemImage: "lock.open", action: requestAccess)
                        .buttonStyle(.borderless)
                        .controlSize(.small)
                        .accessibilityLabel("Make \(info?.name ?? disk.name) readable")
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
        .help(disk.serial.isEmpty ? disk.device : "\(disk.device), serial \(disk.serial)")
    }

    private var detail: String {
        var parts = [disk.shortSize]
        if let info, info.kind != .image { parts.append(info.bus) }
        parts.append(info?.bsdName ?? "")
        if disk.isReadOnly { parts.append("read only") }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}
