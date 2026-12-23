import Foundation

/// Which recovered files to keep, by final extension.
enum FileTypePreset: String, CaseIterable, Identifiable {
    case everything = "Everything"
    case photos = "Photos"
    case videos = "Videos"
    case audio = "Audio"
    case documents = "Documents"
    case archives = "Archives"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .everything: "square.grid.2x2"
        case .photos: "photo"
        case .videos: "film"
        case .audio: "waveform"
        case .documents: "doc.text"
        case .archives: "archivebox"
        }
    }

    var extensions: String {
        switch self {
        case .everything: ""
        case .photos: "jpg, png, gif, bmp, tif, psd, heic, jp2, webp, cr2, cr3, nef, dng, arw, dcr, pef, sr2, raf, orf, rw2, crw, mrw, x3f, raw"
        case .videos: "mov, mp4, 3gp, 3g2, avi, wmv, asf, mkv, webm, mpg, flv, m2ts, mts, ts, mxf, r3d, rm"
        case .audio: "mp3, m4a, wav, flac, ogg, wma, aif, amr, ape, caf, mid, au"
        case .documents: "pdf, doc, docx, xls, xlsx, ppt, pptx, odt, ods, odp, rtf, pages, numbers, epub"
        case .archives: "zip, rar, 7z, gz, bz2, xz, tar, cab"
        }
    }

    /// Whether the extensions field already keeps this whole preset.
    /// `everything` is selected only while the field is empty.
    func isSelected(in text: String) -> Bool {
        let kept = Set(FileTypeFilter.parse(text))
        return self == .everything ? kept.isEmpty : kept.isSuperset(of: FileTypeFilter.parse(extensions))
    }

    /// The field after clicking this preset: adds or removes its extensions and
    /// leaves the others alone. `everything` clears the field.
    func toggled(in text: String) -> String {
        guard self != .everything else { return "" }
        let kept = FileTypeFilter.parse(text)
        let own = FileTypeFilter.parse(extensions)
        let result = isSelected(in: text)
            ? kept.filter { !own.contains($0) }
            : kept + own.filter { !kept.contains($0) }
        return result.joined(separator: ", ")
    }
}

enum FileTypeFilter {
    /// Extensions PhotoRec produces from a format family with a different name.
    private static let families: [String: String] = [
        "heic": "mov", "jp2": "mov", "mp4": "mov", "3gp": "mov", "3g2": "mov", "cr3": "mov", "m4a": "mov",
        "cr2": "tif", "nef": "tif", "dng": "tif", "arw": "tif", "dcr": "tif", "pef": "tif", "sr2": "tif",
        "webp": "riff", "avi": "riff", "wav": "riff", "wmv": "asf", "wma": "asf",
        "docx": "zip", "xlsx": "zip", "pptx": "zip", "odt": "zip", "ods": "zip", "odp": "zip",
        "pages": "zip", "numbers": "zip", "epub": "zip", "apk": "zip", "jar": "zip", "dll": "exe",
        "xls": "doc", "ppt": "doc", "msg": "doc", "vsd": "doc",
        "rtf": "tx?", "webm": "mkv", "mts": "m2ts",
    ]

    /// "png, .ZIP" becomes ["png", "zip"].
    static func parse(_ text: String) -> [String] {
        text.lowercased()
            .split(whereSeparator: { ", ;".contains($0) })
            .map { $0.drop(while: { $0 == "." || $0 == "*" }) }
            .filter { !$0.isEmpty }
            .map(String.init)
    }

    /// The extension, or for a name without one, a known type after its last "_":
    /// "f0018162_bootmgr_exe" is an exe. Other suffixes are part of the name.
    static func type(of fileName: String) -> String {
        let fileExtension = (fileName as NSString).pathExtension.lowercased()
        guard fileExtension.isEmpty, let mark = fileName.lastIndex(of: "_") else { return fileExtension }
        let suffix = fileName[fileName.index(after: mark)...].lowercased()
        return suffixTypes.contains(suffix) ? suffix : ""
    }

    private static let suffixTypes: Set<String> = Set(
        (FileTypePreset.allCases.map(\.extensions) + IgnoreSet.builtIn.map(\.extensions)).flatMap(parse)
    ).union(families.keys).union(["sys"])

    static func family(of fileExtension: String) -> String {
        families[fileExtension] ?? fileExtension
    }
}
