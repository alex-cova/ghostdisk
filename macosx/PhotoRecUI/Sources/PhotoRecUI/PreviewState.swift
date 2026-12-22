import Foundation

/// What the preview pane shows, tagged with the file row it belongs to.
enum PreviewState: Equatable {
    case none
    case loading(String)
    case large(String, Int64)
    case file(String, URL)
    case unavailable(String, String)

    /// Files up to this size preview as soon as they are selected.
    static let automaticSize: UInt64 = 25_000_000
    static let largestSize: UInt64 = 1_000_000_000
}
