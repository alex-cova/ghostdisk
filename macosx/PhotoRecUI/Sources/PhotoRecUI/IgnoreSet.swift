import Foundation

/// A named group of extensions whose recovered files are not kept.
struct IgnoreSet: Identifiable, Codable, Hashable {
    let id: String
    let name: String
    let extensions: String

    static let builtIn = [
        IgnoreSet(id: "programs", name: "Programs", extensions: "exe, dll, elf, class, dex, pyc, apk, jar, deb, rpm"),
        IgnoreSet(id: "fonts", name: "Fonts", extensions: "ttf, woff"),
        IgnoreSet(id: "icons", name: "Icons", extensions: "ico, icns"),
        IgnoreSet(id: "system", name: "System files", extensions: "dat, evtx, lnk, pf, reg, plist, ds_store"),
        IgnoreSet(id: "web", name: "Web and code", extensions: "html, htm, js, json, xml, php, java, py")
    ]

    private static let key = "customIgnoreSets"

    static func load() -> [IgnoreSet] {
        guard let data = UserDefaults.standard.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([IgnoreSet].self, from: data)) ?? []
    }

    static func save(_ sets: [IgnoreSet]) {
        UserDefaults.standard.set(try? JSONEncoder().encode(sets), forKey: key)
    }
}
