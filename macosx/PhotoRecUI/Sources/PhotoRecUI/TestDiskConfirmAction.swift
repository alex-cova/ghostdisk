enum TestDiskConfirmAction: String, Identifiable {
    case writeTable
    case writeMBR
    case deleteTable
    case bootRepair

    var id: String { rawValue }

    var title: String {
        switch self {
        case .writeTable: "Write partition table?"
        case .writeMBR: "Write MBR code?"
        case .deleteTable: "Delete partition table?"
        case .bootRepair: "Write filesystem repair?"
        }
    }

    var message: String {
        switch self {
        case .writeTable:
            "This writes the recovered partition table to the selected disk. A reboot may be required."
        case .writeMBR:
            "This writes a new Intel MBR boot code to the selected disk."
        case .deleteTable:
            "This clears the partition table on the selected disk."
        case .bootRepair:
            "This writes repaired filesystem structures to the selected partition."
        }
    }
}
