import Foundation

struct ToolError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// Decodes a fixed-size, NUL-terminated C char array imported as a tuple.
func string<T>(_ tuple: T) -> String {
    withUnsafeBytes(of: tuple) { bytes in
        String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
    }
}

func requireAbsolute(_ path: String, _ name: String) throws {
    guard path.hasPrefix("/") else { throw ToolError("\(name) must be an absolute path.") }
}

/// "disk4" for "/dev/disk4s1" or "/dev/rdisk4".
private func wholeDisk(_ device: String) -> String? {
    let name = device.replacingOccurrences(of: "/dev/", with: "")
    guard let match = name.prefixMatch(of: /r?(disk[0-9]+)/) else { return nil }
    return String(match.1)
}

/// Every whole disk that stores the volume holding `path`, APFS physical stores included.
private func disksBacking(_ path: String) throws -> Set<String> {
    var info = statfs()
    guard statfs(path, &info) == 0 else { throw ToolError("Cannot inspect \(path).") }
    let device = string(info.f_mntfromname)
    guard device.hasPrefix("/dev/") else { return [] }

    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/sbin/diskutil")
    process.arguments = ["info", "-plist", device]
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    try process.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    guard process.terminationStatus == 0,
        let plist = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
    else { throw ToolError("Cannot tell which disk holds \(path).") }

    let stores = (plist["APFSPhysicalStores"] as? [[String: Any]] ?? [])
        .compactMap { $0["APFSPhysicalStore"] as? String }
    let names = [device, plist["ParentWholeDisk"] as? String].compactMap { $0 } + stores
    return Set(names.compactMap(wholeDisk))
}

/// Writing recovered files onto the source disk would overwrite the data being recovered.
func checkDestination(_ destination: String, source: String) throws {
    try requireAbsolute(destination, "destination")
    var isDirectory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: destination, isDirectory: &isDirectory),
        isDirectory.boolValue
    else { throw ToolError("destination must be an existing directory.") }
    guard source.hasPrefix("/dev/"), let sourceDisk = wholeDisk(source) else { return }
    if try disksBacking(destination).contains(sourceDisk) {
        throw ToolError("destination is on the source disk. Choose a folder on a different disk.")
    }
}
