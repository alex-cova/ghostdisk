import Foundation

/// Loads bundled license texts that ship with the Mac app.
enum LicenseTextStore {
    static func text(named fileName: String) -> String {
        let resource = (fileName as NSString).deletingPathExtension
        let ext = (fileName as NSString).pathExtension
        let bundles = [Bundle.main, Bundle.module]
        for bundle in bundles {
            if let url = bundle.url(forResource: resource, withExtension: ext, subdirectory: "Licenses")
                ?? bundle.url(forResource: resource, withExtension: ext) {
                if let text = try? String(contentsOf: url, encoding: .utf8), !text.isEmpty {
                    return text
                }
            }
        }
        return "The license text for this component is missing from this build."
    }
}
