import SwiftUI

struct FilePreviewPane: View {
    @Environment(TestDiskModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: PhotoRecDesign.sectionSpacing) {
            Group {
                switch model.preview {
                case .none:
                    PreviewPlaceholder()
                case .loading:
                    ProgressView("Reading the file\u{2026}")
                case .large(_, let size):
                    ContentUnavailableView {
                        Label("Large File", systemImage: "doc")
                    } description: {
                        Text("\(size, format: .byteCount(style: .file)). Loading it may take a while.")
                    } actions: {
                        Button("Load Preview", action: loadLarge)
                    }
                case .file(_, let url):
                    FileContentView(url: url).id(url)
                case .unavailable(_, let reason):
                    ContentUnavailableView(
                        "No Preview", systemImage: "eye.slash", description: Text(reason))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if let row = model.selectedRows.first, model.selectedRows.count == 1 {
                Divider()
                VStack(alignment: .leading, spacing: 4) {
                    Text(row.name)
                        .font(.headline)
                        .lineLimit(2)
                        .textSelection(.enabled)
                    if !row.isDirectory {
                        Text(Int64(row.size), format: .byteCount(style: .file))
                            .foregroundStyle(.secondary)
                    }
                    if row.isDeleted {
                        Label("Deleted. The content may be incomplete.", systemImage: "trash")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding()
    }

    private func loadLarge() {
        Task { await model.previewSelection(loadLarge: true) }
    }
}
