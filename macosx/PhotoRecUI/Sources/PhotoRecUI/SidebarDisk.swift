/// A disk as the sidebar shows it, whichever engine listed it.
struct SidebarDisk: Identifiable, Hashable {
    let id: String
    let device: String
    let name: String
    let size: String
    let serial: String
    let isReadOnly: Bool

    /// "250 GB / 232 GiB - 488397168 sectors (RO)" shows as "250 GB".
    var shortSize: String {
        String(size.prefix { $0 != "/" }).trimmingCharacters(in: .whitespaces)
    }
}
