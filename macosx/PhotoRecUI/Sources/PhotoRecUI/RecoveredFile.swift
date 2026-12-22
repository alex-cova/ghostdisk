import Foundation

struct RecoveredFile: Identifiable, Hashable, Sendable {
    var id: URL { url }
    let url: URL
    let size: Int64

    var name: String { url.lastPathComponent }
    var type: String { url.pathExtension.lowercased() }
}
