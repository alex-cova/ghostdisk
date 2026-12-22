struct TestDiskArchOption: Identifiable, Hashable {
    let id: Int
    /// The engine's internal name, such as `partition_gpt`.
    let name: String

    var title: String {
        switch name {
        case "partition_i386": "Intel / MBR: PCs, USB drives, memory cards"
        case "partition_gpt": "GPT: Macs, modern PCs, drives over 2 TB"
        case "partition_humax": "Humax: Humax TV recorders"
        case "partition_mac": "Apple Partition Map: PowerPC Macs, old iPods"
        case "partition_none": "None: no partition table"
        case "partition_sun": "Sun: Solaris on SPARC"
        case "partition_xbox": "Xbox: original Xbox drives"
        default: name
        }
    }

    var detail: String {
        switch name {
        case "partition_i386":
            "The classic layout, used by Windows and Linux PCs and by most memory cards and USB sticks. Limited to 2 TB with 512-byte sectors."
        case "partition_gpt":
            "The current standard, used by Intel and Apple silicon Macs and by UEFI PCs."
        case "partition_humax":
            "The layout of drives taken from Humax set-top box recorders."
        case "partition_mac":
            "Used by PowerPC Macs and Mac-formatted iPods. Newer Macs use GPT."
        case "partition_none":
            "The filesystem starts at the beginning of the disk, as on some memory cards and USB sticks."
        case "partition_sun":
            "The disk label used by Sun Solaris on SPARC machines."
        case "partition_xbox":
            "The fixed layout of the original Xbox hard drive."
        default:
            ""
        }
    }
}
