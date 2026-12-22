struct TestDiskFileRow: Identifiable, Hashable {
    var id: String { "\(index)-\(inode)-\(name)-\(size)" }
    let index: Int
    let name: String
    let size: UInt64
    let inode: UInt32
    let isDirectory: Bool
    let isDeleted: Bool
}
