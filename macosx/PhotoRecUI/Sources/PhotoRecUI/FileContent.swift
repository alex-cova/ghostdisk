import AppKit
import AVFoundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers

/// A recovered file, decoded for the preview pane. Drawn inside the app, because
/// Quick Look does not work reliably for an app started with sudo.
enum FileContent: @unchecked Sendable {
    case image(CGImage)
    case text(String)
    case media
    case pdf
    /// No preview for this file, so its bytes are shown.
    case hex

    static func load(_ url: URL) async -> FileContent {
        await Task.detached(priority: .userInitiated) { await decode(url) }.value
    }

    private static func decode(_ url: URL) async -> FileContent {
        let type = UTType(filenameExtension: FileTypeFilter.type(of: url.lastPathComponent)) ?? .data
        if type.conforms(to: .pdf) { return PDFDocument(url: url) == nil ? .hex : .pdf }
        if type.conforms(to: .audiovisualContent) {
            let playable = (try? await AVURLAsset(url: url).load(.isPlayable)) ?? false
            return playable ? .media : .hex
        }
        if type.conforms(to: .image) {
            let options = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 1200
            ] as CFDictionary
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else {
                return .hex
            }
            return .image(image)
        }
        guard let handle = try? FileHandle(forReadingFrom: url) else { return .hex }
        defer { try? handle.close() }
        let limit = 40_000
        let data = (try? handle.read(upToCount: limit)) ?? Data()
        if !data.contains(0) {
            // The limit can cut the last character in two.
            for cut in 0...(data.count == limit ? 3 : 0) {
                if let text = String(data: data.dropLast(cut), encoding: .utf8), !text.isEmpty {
                    return .text(text)
                }
            }
        }
        return .hex
    }
}
