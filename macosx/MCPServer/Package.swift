// swift-tools-version: 6.2
import PackageDescription

let engineDir = "\(Context.packageDirectory)/../../src"

let package = Package(
    name: "PhotoRecMCP",
    platforms: [.macOS("15.0")],
    products: [
        .executable(name: "photorec-mcp", targets: ["PhotoRecMCP"])
    ],
    dependencies: [
        .package(url: "https://github.com/modelcontextprotocol/swift-sdk.git", from: "1.0.0")
    ],
    targets: [
        .executableTarget(
            name: "PhotoRecMCP",
            dependencies: [
                "CRecovery",
                .product(name: "MCP", package: "swift-sdk"),
            ],
            linkerSettings: [
                .unsafeFlags(["-L", engineDir, "-L", "/opt/homebrew/lib"]),
                .linkedLibrary("photoreccore"),
                .linkedLibrary("jpeg"),
                .linkedLibrary("z"),
                .linkedLibrary("iconv"),
                .linkedLibrary("c++"),
            ]
        ),
        .systemLibrary(name: "CRecovery"),
    ]
)
