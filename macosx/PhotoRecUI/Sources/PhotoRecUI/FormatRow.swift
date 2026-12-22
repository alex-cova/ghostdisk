import Foundation

@MainActor
@Observable
final class FormatRow: Identifiable {
    let id: Int
    let extensionName: String
    let description: String
    var enabled: Bool
    let enableByDefault: Bool

    init(id: Int, extensionName: String, description: String, enabled: Bool, enableByDefault: Bool) {
        self.id = id
        self.extensionName = extensionName
        self.description = description
        self.enabled = enabled
        self.enableByDefault = enableByDefault
    }
}
