// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "PhotoRecUI",
    platforms: [.macOS("27.0")],
    products: [
        .executable(name: "GhostDisk", targets: ["PhotoRecUI"])
    ],
    targets: [
        .executableTarget(
            name: "PhotoRecUI",
            dependencies: ["CPhotoRec"],
            path: "Sources/PhotoRecUI",
            resources: [
                .copy("Licenses")
            ],
            linkerSettings: [
                .unsafeFlags([
                    "-L", "../../src",
                    "-L", "/opt/homebrew/lib",
                    "-lz",
                    "-liconv",
                    "-ljpeg",
                    "-lc++"
                ])
            ]
        ),
        .systemLibrary(
            name: "CPhotoRec",
            path: "Sources/CPhotoRec"
        )
    ]
)