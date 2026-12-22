import Foundation

struct TestDiskDiskRow: Identifiable, Hashable {
    var id: String { device.isEmpty ? title : device }
    let index: Int
    let title: String
    let serial: String
    let device: String
    let size: UInt64
    let sectorSize: UInt32
    let cylinders: UInt32
    let heads: UInt32
    let sectors: UInt32
    let writable: Bool
    let archName: String

    var isDiskImage: Bool { !device.hasPrefix("/dev/") }

    var shortTitle: String {
        if isDiskImage {
            return URL(fileURLWithPath: device).lastPathComponent
        }
        return device
    }

    var sizeSummary: String {
        if let range = title.range(of: " - ") {
            return String(title[range.upperBound...])
        }
        return title
    }
}
