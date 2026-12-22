import Foundation

/// Tells whether writing to a folder would write onto the disk being read.
enum SourceDisk {
    static func holds(_ folder: URL, source: String) -> Bool {
        guard source.hasPrefix("/dev/"), let device = volumeDevice(for: folder) else { return false }
        let sourceDisk = physicalWholeDisk(for: source)
        return !sourceDisk.isEmpty && sourceDisk == physicalWholeDisk(for: device)
    }

    private static func volumeDevice(for url: URL) -> String? {
        var stats = statfs()
        let result = url.path.withCString { path in
            statfs(path, &stats)
        }
        guard result == 0 else { return nil }
        return withUnsafePointer(to: stats.f_mntfromname) { ptr in
            ptr.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { cString in
                String(cString: cString)
            }
        }
    }

    private static func physicalWholeDisk(for device: String) -> String {
        var current = normalizeBSDName(device)
        for _ in 0..<4 {
            guard let store = apfsPhysicalStore(for: current) else { break }
            current = normalizeBSDName(store)
        }
        return wholeDiskName(current)
    }

    private static func apfsPhysicalStore(for bsdName: String) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/diskutil")
        process.arguments = ["info", "-plist", bsdName]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = Pipe()
        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            return nil
        }
        guard process.terminationStatus == 0 else { return nil }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        guard let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
            return nil
        }
        if let stores = plist["APFSPhysicalStores"] as? [[String: Any]],
           let store = stores.first?["APFSPhysicalStore"] as? String {
            return store
        }
        if let parent = plist["ParentWholeDisk"] as? String, parent != bsdName {
            return parent
        }
        return nil
    }

    private static func normalizeBSDName(_ device: String) -> String {
        var name = device
        if name.hasPrefix("/dev/") {
            name.removeFirst(5)
        }
        if name.hasPrefix("rdisk") {
            name.removeFirst()
        }
        return name
    }

    private static func wholeDiskName(_ bsdName: String) -> String {
        if let range = bsdName.range(of: #"^disk\d+"#, options: .regularExpression) {
            return String(bsdName[range])
        }
        return bsdName
    }
}
