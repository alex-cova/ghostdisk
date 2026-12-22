/// The three things a person comes to the app to do.
enum AppScreen: String, CaseIterable, Identifiable {
    case scan
    case browse
    case repair

    var id: String { rawValue }

    var title: String {
        switch self {
        case .browse: "Browse Files"
        case .scan: "Recover Files"
        case .repair: "Repair"
        }
    }

    var subtitle: String {
        switch self {
        case .browse: "Browse by name and folder"
        case .scan: "Recover files by content"
        case .repair: "Recover files before writing changes"
        }
    }

    var usesTestDisk: Bool { self != .scan }
}
