import AppKit
import SwiftUI

struct RecoveredPreviewPane: View {
    @Environment(RecoveryModel.self) private var model

    var body: some View {
        if let file = model.recovered.selected {
            VStack(alignment: .leading, spacing: PhotoRecDesign.sectionSpacing) {
                FileContentView(url: file.url).id(file.url)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                Divider()
                Text(file.name)
                    .font(.headline)
                    .lineLimit(2)
                    .textSelection(.enabled)
                Text(file.size, format: .byteCount(style: .file))
                    .foregroundStyle(.secondary)
                HStack {
                    Button("Open") { NSWorkspace.shared.open(file.url) }
                    Button("Show in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([file.url])
                    }
                }
            }
            .padding()
        } else {
            PreviewPlaceholder()
        }
    }
}
