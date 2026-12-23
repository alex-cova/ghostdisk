import DiskArbitration
import Foundation
import IOKit

/// Names and classifies disks the way Disk Utility does.
enum DiskCatalog {
    /// Volumes macOS keeps for itself, which say nothing about whose disk it is.
    private static let systemVolumes: Set = [
        "EFI", "Data", "Preboot", "Recovery", "VM", "Update", "xART", "iSCPreboot", "Hardware"
    ]

    /// Keyed by the device path given. Reads the I/O registry, so call it off the main thread.
    static func describe(_ devices: [String]) -> [String: DiskDescription] {
        let volumes = volumeNames()
        var result: [String: DiskDescription] = [:]
        for device in devices {
            guard let bsdName = bsdName(of: device) else {
                let file = URL(fileURLWithPath: device).lastPathComponent
                result[device] = DiskDescription(kind: .image, name: file, bus: "File", bsdName: "", parent: nil)
                continue
            }
            let parent = physicalDisk(of: bsdName)
            let info = description(of: parent ?? bsdName)
            let names = volumes
                .filter { $0.disk == bsdName || physicalDisk(of: $0.disk) == bsdName }
                .map(\.name)
                .filter { !systemVolumes.contains($0) }
            // "NO NAME" is a FAT volume nobody labelled; only show it when there is nothing better.
            let labelled = names.filter { $0 != "NO NAME" }
            // "Macintosh HD" rather than "Macintosh HD - Data".
            let name = Set(labelled.isEmpty ? names : labelled).sorted { ($0.count, $0) < ($1.count, $1) }.prefix(2).joined(separator: ", ")
            let model = (info?[kDADiskDescriptionDeviceModelKey] as? String ?? "")
                .trimmingCharacters(in: .whitespaces)
            result[device] = DiskDescription(
                kind: kind(info),
                name: !name.isEmpty ? name : parent != nil ? "APFS container" : !model.isEmpty ? model : bsdName,
                bus: info?[kDADiskDescriptionDeviceProtocolKey] as? String ?? "",
                bsdName: bsdName,
                parent: parent)
        }
        return result
    }

    /// True for the Mac's own storage. A connected disk macOS cannot describe counts too,
    /// to stay careful; one that has been disconnected does not.
    static func isInternal(_ device: String) -> Bool {
        guard let bsdName = bsdName(of: device),
              FileManager.default.fileExists(atPath: device) else { return false }
        return kind(description(of: physicalDisk(of: bsdName) ?? bsdName)) == .internalDisk
    }

    /// Where the disk selected before a refresh is now. The serial number finds a drive
    /// that reconnected under another device name.
    static func index(of previous: (device: String, serial: String),
                      in disks: [(device: String, serial: String)]) -> Int? {
        disks.firstIndex { $0 == previous }
            ?? (previous.serial.isEmpty ? nil : disks.firstIndex { $0.serial == previous.serial })
    }

    private static func kind(_ info: [CFString: Any]?) -> DiskKind {
        guard let info else { return .internalDisk }
        if info[kDADiskDescriptionDeviceProtocolKey] as? String == "Virtual Interface"
            || info[kDADiskDescriptionDeviceModelKey] as? String == "Disk Image" {
            return .image
        }
        return info[kDADiskDescriptionDeviceInternalKey] as? Bool == false ? .external : .internalDisk
    }

    private static func bsdName(of device: String) -> String? {
        guard device.hasPrefix("/dev/") else { return nil }
        let name = device.dropFirst(5)
        return String(name.hasPrefix("rdisk") ? name.dropFirst() : name)
    }

    private static func description(of bsdName: String) -> [CFString: Any]? {
        guard let session = DASessionCreate(kCFAllocatorDefault),
              let disk = DADiskCreateFromBSDName(kCFAllocatorDefault, session, bsdName) else { return nil }
        return DADiskCopyDescription(disk) as? [CFString: Any]
    }

    private static func volumeNames() -> [(disk: String, name: String)] {
        let entries = (try? FileManager.default.contentsOfDirectory(atPath: "/dev")) ?? []
        return entries.compactMap { entry in
            guard let whole = wholeDisk(of: entry),
                  let name = description(of: entry)?[kDADiskDescriptionVolumeNameKey] as? String else { return nil }
            return (whole, name)
        }
    }

    private static func wholeDisk(of bsdName: String) -> String? {
        bsdName.prefixMatch(of: #/disk[0-9]+/#).map { String($0.output) }
    }

    /// The first disk underneath this one in the I/O registry, such as disk0 under an APFS container.
    private static func physicalDisk(of bsdName: String) -> String? {
        var entry = IOServiceGetMatchingService(kIOMainPortDefault, IOBSDNameMatching(kIOMainPortDefault, 0, bsdName))
        while entry != 0 {
            var above: io_registry_entry_t = 0
            let status = IORegistryEntryGetParentEntry(entry, kIOServicePlane, &above)
            IOObjectRelease(entry)
            guard status == KERN_SUCCESS else { return nil }
            entry = above
            if let name = IORegistryEntryCreateCFProperty(entry, "BSD Name" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? String,
               let whole = wholeDisk(of: name), whole != bsdName {
                IOObjectRelease(entry)
                return whole
            }
        }
        return nil
    }
}
