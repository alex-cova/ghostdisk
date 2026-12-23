import AppKit
import SwiftUI

struct HexView: View {
    let url: URL
    @State private var offset: UInt64 = 0
    @State private var page: HexDump.Page?
    @State private var failed = false

    var body: some View {
        Group {
            if failed {
                ContentUnavailableView(
                    "Cannot Open This File", systemImage: "exclamationmark.triangle",
                    description: Text("It may be damaged or only partly recoverable."))
            } else if let page {
                if page.fileSize == 0 {
                    ContentUnavailableView("Empty File", systemImage: "doc")
                } else {
                    VStack(spacing: PhotoRecDesign.rowSpacing) {
                        rows(page.data)
                        if page.fileSize > UInt64(HexDump.pageSize) {
                            pager(page.fileSize)
                        }
                    }
                }
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: offset) {
            let loaded = await HexDump.read(url, at: offset)
            guard !Task.isCancelled else { return }
            page = loaded
            failed = loaded == nil
        }
    }

    /// As many bytes per row as fit: 16, 8 or 4.
    private func rows(_ data: Data) -> some View {
        GeometryReader { geometry in
            let font = NSFont.monospacedSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
            let characterWidth = ("0" as NSString).size(withAttributes: [.font: font]).width
            // A row of n bytes is 4n + 11 characters.
            let width: Int = [16, 8].first(where: { Double(4 * $0 + 11) * characterWidth <= geometry.size.width }) ?? 4
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(stride(from: 0, to: data.count, by: width)), id: \.self) { start in
                        Text(HexDump.line(data, start: start, width: width, offset: offset))
                            .lineLimit(1)
                    }
                }
                .font(Font(font))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            // A new page starts at its top.
            .id(offset)
        }
    }

    private func pager(_ fileSize: UInt64) -> some View {
        let size = UInt64(HexDump.pageSize)
        return HStack {
            Button("Previous Page", systemImage: "chevron.left") { offset -= size }
                .disabled(offset == 0)
            Spacer()
            Text("Page \(offset / size + 1) of \((fileSize - 1) / size + 1)")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Spacer()
            Button("Next Page", systemImage: "chevron.right") { offset += size }
                .disabled(offset + size >= fileSize)
        }
        .labelStyle(.iconOnly)
    }
}
