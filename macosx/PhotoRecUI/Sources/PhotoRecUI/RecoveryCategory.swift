enum RecoveryCategory: String, CaseIterable, Hashable {
    case photos = "Photos"
    case videos = "Videos"
    case audio = "Audio"
    case documents = "Documents"
    case archives = "Archives"
    case other = "Other"

    var symbol: String {
        switch self {
        case .photos: "photo"
        case .videos: "film"
        case .audio: "waveform"
        case .documents: "doc.text"
        case .archives: "archivebox"
        case .other: "doc"
        }
    }

    private static let byExtension: [String: Self] = {
        let groups: [(Self, FileTypePreset, String)] = [
            (.photos, .photos, "jpeg tiff heif avif svg ico"),
            (.videos, .videos, "mpeg m4v vob ogv"),
            (.audio, .audio, "aiff aac opus m4b"),
            (.documents, .documents, "txt csv md html xml docm xlsm pptm"),
            (.archives, .archives, "bz tgz gzip")
        ]
        var result: [String: Self] = [:]
        for (category, preset, additional) in groups {
            for ext in FileTypeFilter.parse(preset.extensions + " " + additional) {
                result[ext] = category
            }
        }
        return result
    }()

    static func matching(_ fileExtension: String) -> Self {
        byExtension[fileExtension] ?? .other
    }
}
