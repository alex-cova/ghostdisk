struct DiskDescription: Sendable {
    let kind: DiskKind
    /// Volume names, else the hardware model.
    let name: String
    let bus: String
    let bsdName: String
    /// The disk an APFS container is stored on.
    let parent: String?
}
