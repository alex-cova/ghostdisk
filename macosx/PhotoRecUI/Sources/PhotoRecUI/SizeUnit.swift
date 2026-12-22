/// Decimal units, as Finder shows sizes.
enum SizeUnit: String, CaseIterable, Identifiable {
    case kilobytes = "KB"
    case megabytes = "MB"

    var id: String { rawValue }

    var bytes: Double {
        switch self {
        case .kilobytes: 1_000
        case .megabytes: 1_000_000
        }
    }
}
