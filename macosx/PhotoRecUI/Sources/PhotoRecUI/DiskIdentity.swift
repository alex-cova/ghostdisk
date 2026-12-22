import DiskArbitration
import Foundation

/// What macOS knows about a disk, so the sidebar can say which one it is.
struct DiskIdentity {
    let summary: String
    let symbol: String
    let isExternal: Bool

    init(device: String) {
        guard device.hasPrefix("/dev/") else {
            self.init(summary: "Disk image file", symbol: "doc")
            return
        }
        let name = device.dropFirst(5)
        let bsdName = String(name.hasPrefix("rdisk") ? name.dropFirst() : name)
        guard let session = DASessionCreate(kCFAllocatorDefault),
              let disk = DADiskCreateFromBSDName(kCFAllocatorDefault, session, bsdName),
              let info = DADiskCopyDescription(disk) as? [CFString: Any] else {
            self.init(summary: "Unknown disk", symbol: "questionmark.circle")
            return
        }
        let bus = info[kDADiskDescriptionDeviceProtocolKey] as? String ?? ""
        let model = (info[kDADiskDescriptionDeviceModelKey] as? String ?? "")
            .trimmingCharacters(in: .whitespaces)
        let isInternal = info[kDADiskDescriptionDeviceInternalKey] as? Bool ?? false
        // An APFS container appears as a disk of its own, on top of a real one.
        let isContainer = info[kDADiskDescriptionMediaContentKey] as? String
            == "EF57347C-0000-11AA-AA11-00306543ECAC"

        if bus == "Virtual Interface" || model == "Disk Image" {
            self.init(summary: isContainer ? "Mounted disk image (APFS container)" : "Mounted disk image", symbol: "doc")
        } else {
            var parts = [isInternal ? "Internal" : "External", bus, model]
            if isContainer {
                parts.append("APFS container")
            }
            self.init(
                summary: parts.filter { !$0.isEmpty }.joined(separator: " · "),
                symbol: isInternal ? "internaldrive" : "externaldrive",
                isExternal: !isInternal)
        }
    }

    private init(summary: String, symbol: String, isExternal: Bool = false) {
        self.summary = summary
        self.symbol = symbol
        self.isExternal = isExternal
    }

    /// Drops each /dev/rdiskN that only repeats a listed /dev/diskN.
    static func withoutRawDuplicates<Row>(_ rows: [Row], device: (Row) -> String) -> [Row] {
        let listed = Set(rows.map(device))
        return rows.filter { row in
            let path = device(row)
            return !(path.hasPrefix("/dev/rdisk") && listed.contains("/dev/" + path.dropFirst(6)))
        }
    }
}
