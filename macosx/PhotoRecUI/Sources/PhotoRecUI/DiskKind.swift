/// Where a disk lives, in the order the sidebar lists them.
enum DiskKind: CaseIterable, Identifiable, Sendable {
    case external
    case internalDisk
    case image

    var id: Self { self }

    var title: String {
        switch self {
        case .internalDisk: "Internal"
        case .external: "External"
        case .image: "Disk Images"
        }
    }

    var symbol: String {
        switch self {
        case .internalDisk: "internaldrive"
        case .external: "externaldrive"
        case .image: "doc.zipper"
        }
    }
}
