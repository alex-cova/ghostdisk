import Foundation

/// The third-party software GhostDisk documents in the licenses window.
enum ThirdPartyCatalog {
    static let components: [ThirdPartyComponent] = [
        ThirdPartyComponent(
            id: "ghostdisk",
            name: "GhostDisk",
            kind: .application,
            licenseName: "GNU GPL v2 or later",
            summary: "The Mac app, including the SwiftUI interface and the C bridges to PhotoRec and TestDisk. GhostDisk is a derivative of those engines and is distributed under the same license.",
            homepage: URL(string: "https://www.gnu.org/licenses/old-licenses/gpl-2.0.html"),
            licenseFile: "GPL-2.0.txt"
        ),
        ThirdPartyComponent(
            id: "photorec",
            name: "PhotoRec",
            kind: .engine,
            licenseName: "GNU GPL v2 or later",
            summary: "File carving engine by Christophe Grenier. PhotoRec recovers files by content from disks and disk images.",
            homepage: URL(string: "https://www.cgsecurity.org/wiki/PhotoRec"),
            licenseFile: "GPL-2.0.txt"
        ),
        ThirdPartyComponent(
            id: "testdisk",
            name: "TestDisk",
            kind: .engine,
            licenseName: "GNU GPL v2 or later",
            summary: "Partition and filesystem engine by Christophe Grenier. TestDisk analyses partition tables, lists files, and can repair boot sectors.",
            homepage: URL(string: "https://www.cgsecurity.org/wiki/TestDisk"),
            licenseFile: "GPL-2.0.txt"
        ),
        ThirdPartyComponent(
            id: "linux-ntfs",
            name: "Linux-NTFS",
            kind: .bundledCode,
            licenseName: "GNU GPL v2 or later",
            summary: "NTFS directory, I/O, and undelete code adapted from the Linux-NTFS project. Copyright remains with the original authors, including Anton Altaparmakov, Richard Russon, Lode Leroy, and Holger Ohmacht.",
            homepage: URL(string: "https://www.gnu.org/licenses/old-licenses/gpl-2.0.html"),
            licenseFile: "GPL-2.0.txt"
        ),
        ThirdPartyComponent(
            id: "libhfs",
            name: "libhfs",
            kind: .bundledCode,
            licenseName: "GNU GPL v2 or later",
            summary: "HFS+ structure definitions adapted from libhfs. Original work by Robert Leslie, with later work by Klaus Halfmann and Brad Boyer.",
            homepage: URL(string: "https://www.gnu.org/licenses/old-licenses/gpl-2.0.html"),
            licenseFile: "GPL-2.0.txt"
        ),
        ThirdPartyComponent(
            id: "gpart",
            name: "gpart",
            kind: .bundledCode,
            licenseName: "GNU GPL v2 or later",
            summary: "Linux LVM physical volume guessing adapted from gpart by Michail Brzitwa.",
            homepage: URL(string: "https://www.gnu.org/licenses/old-licenses/gpl-2.0.html"),
            licenseFile: "GPL-2.0.txt"
        ),
        ThirdPartyComponent(
            id: "linux-fs-headers",
            name: "Linux filesystem headers",
            kind: .bundledCode,
            licenseName: "GNU GPL v2",
            summary: "XFS, UFS, and ReFS headers in the TestDisk engine are marked as GNU GPL version 2. Those files do not grant the later-version option used by most of the rest of the engine.",
            homepage: URL(string: "https://www.gnu.org/licenses/old-licenses/gpl-2.0.html"),
            licenseFile: "GPL-2.0.txt"
        ),
        ThirdPartyComponent(
            id: "zlib",
            name: "zlib",
            kind: .linkedLibrary,
            licenseName: "zlib License",
            summary: "Compression library used by PhotoRec to read gzip-compressed content. The Mac app links the system zlib.",
            homepage: URL(string: "https://www.zlib.net/"),
            licenseFile: "zlib.txt"
        ),
        ThirdPartyComponent(
            id: "libjpeg-turbo",
            name: "libjpeg-turbo",
            kind: .linkedLibrary,
            licenseName: "IJG License and BSD-3-Clause",
            summary: "JPEG library bundled with GhostDisk.app. This software is based in part on the work of the Independent JPEG Group.",
            homepage: URL(string: "https://www.libjpeg-turbo.org/"),
            licenseFile: "libjpeg-turbo.txt"
        ),
        ThirdPartyComponent(
            id: "libiconv",
            name: "libiconv",
            kind: .linkedLibrary,
            licenseName: "BSD-2-Clause",
            summary: "Character-set conversion library linked by the Mac app. The macOS iconv interface carries the Citrus Project and FreeBSD notice.",
            homepage: URL(string: "https://opensource.apple.com/"),
            licenseFile: "libiconv.txt"
        ),
        ThirdPartyComponent(
            id: "mcp-sdk",
            name: "MCP Swift SDK",
            kind: .mcpServer,
            licenseName: "MIT and Apache-2.0",
            summary: "Protocol SDK used by the PhotoRec MCP server. The project is moving from the MIT License to Apache-2.0. Some earlier contributions remain under MIT.",
            homepage: URL(string: "https://github.com/modelcontextprotocol/swift-sdk"),
            licenseFile: "MCP-SDK.txt"
        ),
        ThirdPartyComponent(
            id: "yams",
            name: "Yams",
            kind: .mcpServer,
            licenseName: "MIT License",
            summary: "YAML library pulled in by the MCP Swift SDK.",
            homepage: URL(string: "https://github.com/jpsim/Yams"),
            licenseFile: "MIT-Yams.txt"
        ),
        ThirdPartyComponent(
            id: "swift-apple-packages",
            name: "SwiftNIO and related Apple packages",
            kind: .mcpServer,
            licenseName: "Apache-2.0",
            summary: "The MCP server also uses SwiftNIO, Swift Crypto, Swift Log, Swift Collections, Swift Atomics, Swift System, and Swift ASN.1. Those packages are licensed under Apache-2.0.",
            homepage: URL(string: "https://github.com/apple/swift-nio"),
            licenseFile: "Apache-2.0.txt"
        ),
        ThirdPartyComponent(
            id: "libewf",
            name: "libewf",
            kind: .optionalLibrary,
            licenseName: "GNU LGPL v3 or later",
            summary: "Optional library for Expert Witness Compression Format images. TestDisk and PhotoRec can use it when it is present at build time. This Mac build does not link it.",
            homepage: URL(string: "https://github.com/libyal/libewf"),
            licenseFile: "libewf.txt"
        ),
        ThirdPartyComponent(
            id: "libext2fs",
            name: "libext2fs",
            kind: .optionalLibrary,
            licenseName: "GNU LGPL",
            summary: "Optional library from e2fsprogs, used to list files on ext2, ext3, and ext4 partitions. This Mac build does not link it.",
            homepage: URL(string: "https://e2fsprogs.sourceforge.net/"),
            licenseFile: "libext2fs.txt"
        ),
        ThirdPartyComponent(
            id: "libntfs",
            name: "libntfs and ntfs-3g",
            kind: .optionalLibrary,
            licenseName: "GNU GPL v2 or later",
            summary: "Optional NTFS libraries that TestDisk can use to list files. This Mac build uses the bundled Linux-NTFS derived code instead.",
            homepage: URL(string: "https://www.tuxera.com/community/open-source-ntfs-3g/"),
            licenseFile: "GPL-2.0.txt"
        ),
        ThirdPartyComponent(
            id: "libreiserfs",
            name: "libreiserfs",
            kind: .optionalLibrary,
            licenseName: "GNU GPL v2 or later",
            summary: "Optional library used to list files on ReiserFS partitions. This Mac build does not link it.",
            homepage: URL(string: "https://www.gnu.org/licenses/old-licenses/gpl-2.0.html"),
            licenseFile: "GPL-2.0.txt"
        ),
    ]

    static func components(matching query: String) -> [ThirdPartyComponent] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return components }
        return components.filter { component in
            component.name.localizedStandardContains(trimmed)
                || component.licenseName.localizedStandardContains(trimmed)
                || component.summary.localizedStandardContains(trimmed)
        }
    }

    static func components(of kind: ThirdPartyKind, matching query: String) -> [ThirdPartyComponent] {
        components(matching: query).filter { $0.kind == kind }
    }
}
