import AppKit
import ImageIO
import UniformTypeIdentifiers

/// A recovered file, decoded for the preview pane. Drawn inside the app, because
/// Quick Look does not work reliably for an app started with sudo.
enum FileContent: @unchecked Sendable {
    case image(CGImage)
    case text(String)
    case media
    case pdf
    case unreadable
    case unsupported

    static func load(_ url: URL) async -> FileContent {
        await Task.detached(priority: .userInitiated) { decode(url) }.value
    }

    private static func decode(_ url: URL) -> FileContent {
        let type = UTType(filenameExtension: url.pathExtension) ?? .data
        if type.conforms(to: .pdf) { return .pdf }
        if type.conforms(to: .audiovisualContent) { return .media }
        if type.conforms(to: .image) {
            let options = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 1200
            ] as CFDictionary
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else {
                return .unreadable
            }
            return .image(image)
        }
        guard let handle = try? FileHandle(forReadingFrom: url) else { return .unreadable }
        defer { try? handle.close() }
        let data = (try? handle.read(upToCount: 40_000)) ?? Data()
        if !data.contains(0), let text = String(data: data, encoding: .utf8), !text.isEmpty {
            return .text(text)
        }
        return .unsupported
    }
}
