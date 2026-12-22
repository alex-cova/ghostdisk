import DiskArbitration
import Foundation

/// External disks this user cannot read yet, and how to grant read access to one.
enum DiskAccess {
    /// Physical external disks without read permission. Internal disks and disk images are never offered.
    static func unreadableExternalDisks() -> [SidebarDisk] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: "/dev")) ?? []
        return names
            .filter { isWholeDisk("/dev/" + $0) }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .compactMap { name in
                let device = "/dev/" + name
                guard access(device, R_OK) != 0, isPhysicalExternal(device) else { return nil }
                return SidebarDisk(id: device, device: device, name: device, size: size(of: name),
                                   serial: "", isReadOnly: false)
            }
    }

    /// The same change, for running in Terminal.
    static func terminalCommand(for device: String) -> String {
        "sudo chmod o+r \(device) \(device.replacing("/dev/disk", with: "/dev/rdisk"))"
    }

    /// Asks for an administrator password, then lets every user read the disk until
    /// it is unplugged or the Mac restarts. Returns an error message, or nil.
    static func makeReadable(_ device: String) async -> String? {
        await Task.detached {
            // The path goes into a root shell command, so accept nothing but /dev/diskN.
            guard isWholeDisk(device), isPhysicalExternal(device) else {
                return "Only external disks can be made readable."
            }
            let raw = device.replacing("/dev/disk", with: "/dev/rdisk")
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = [
                "-e",
                "do shell script \"/bin/chmod o+r \(device) \(raw)\" with prompt \"GhostDisk needs permission to read \(device).\" with administrator privileges"
            ]
            let errors = Pipe()
            process.standardError = errors
            do {
                try process.run()
            } catch {
                return error.localizedDescription
            }
            let output = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            process.waitUntilExit()
            // -128 means the password dialog was cancelled.
            if process.terminationStatus == 0 || output.contains("-128") { return nil }
            // macOS privacy protection refuses this even to an administrator.
            if output.contains("Operation not permitted") {
                return """
                macOS blocked GhostDisk from changing this disk. Either turn on Full Disk Access for GhostDisk, then quit and reopen it, or run this in Terminal and click Refresh:

                \(terminalCommand(for: device))
                """
            }
            return "Could not change the permission. \(output)"
        }.value
    }

    static func isWholeDisk(_ device: String) -> Bool {
        device.wholeMatch(of: #/\/dev\/disk[0-9]+/#) != nil
    }

    private static func isPhysicalExternal(_ device: String) -> Bool {
        let identity = DiskIdentity(device: device)
        return identity.isExternal && !identity.summary.hasSuffix("APFS container")
    }

    private static func size(of bsdName: String) -> String {
        guard let session = DASessionCreate(kCFAllocatorDefault),
              let disk = DADiskCreateFromBSDName(kCFAllocatorDefault, session, bsdName),
              let info = DADiskCopyDescription(disk) as? [CFString: Any],
              let bytes = info[kDADiskDescriptionMediaSizeKey] as? Int64 else { return "" }
        return bytes.formatted(.byteCount(style: .file))
    }
}
