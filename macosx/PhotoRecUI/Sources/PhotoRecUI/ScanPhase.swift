/// Where the current scan is, as the results header shows it.
enum ScanPhase {
    case scanning
    case stopping
    case finished
    case stopped
    case failed

    var title: String {
        switch self {
        case .scanning: "Scanning"
        case .stopping: "Stopping"
        case .finished: "Scan finished"
        case .stopped: "Scan stopped"
        case .failed: "Scan failed"
        }
    }

    var symbol: String? {
        switch self {
        case .scanning, .stopping: nil
        case .finished: "checkmark.circle.fill"
        case .stopped: "stop.circle.fill"
        case .failed: "exclamationmark.triangle.fill"
        }
    }
}
