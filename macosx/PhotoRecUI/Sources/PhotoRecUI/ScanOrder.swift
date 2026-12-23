/// The order a new scan reads the partition in.
enum ScanOrder: String, CaseIterable, Identifiable {
    case beginning = "Start to end"
    case position = "From a position"
    case random = "Random"

    var id: String { rawValue }
}
