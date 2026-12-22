/// Groups in the third-party licenses window.
enum ThirdPartyKind: String, CaseIterable, Identifiable {
    case application
    case engine
    case bundledCode
    case linkedLibrary
    case mcpServer
    case optionalLibrary

    var id: String { rawValue }

    var title: String {
        switch self {
        case .application: "GhostDisk"
        case .engine: "Recovery engines"
        case .bundledCode: "Code included in the engines"
        case .linkedLibrary: "Libraries used by the Mac app"
        case .mcpServer: "MCP server"
        case .optionalLibrary: "Optional libraries not in this Mac build"
        }
    }
}
