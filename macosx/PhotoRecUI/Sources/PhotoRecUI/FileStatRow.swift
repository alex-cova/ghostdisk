/// A single dashboard row, derived from the same files as the results table.
struct FileStatRow: Identifiable, Equatable {
    let category: RecoveryCategory
    let count: Int
    var id: RecoveryCategory { category }
}
