import Foundation

/// One piece of software whose license GhostDisk records.
struct ThirdPartyComponent: Identifiable, Hashable {
    let id: String
    let name: String
    let kind: ThirdPartyKind
    let licenseName: String
    let summary: String
    let homepage: URL?
    let licenseFile: String
}
