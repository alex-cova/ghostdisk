/// A partition reported while a search is still running.
struct FoundPartition: Identifiable, Hashable {
    let id: Int
    let filesystem: String
    let label: String
    let size: UInt64
    let offset: UInt64
    /// False when it claims to end past the end of the disk.
    let fits: Bool
}
