struct PartitionRow: Identifiable, Hashable {
    var id: String { "\(order)-\(offset)-\(size)" }
    let index: Int
    let order: Int
    let flags: String
    let typeName: String
    let filesystem: String
    let label: String
    let size: UInt64
    let offset: UInt64
    let modeExt2: Bool
    let freeSpaceSupported: Bool
}
