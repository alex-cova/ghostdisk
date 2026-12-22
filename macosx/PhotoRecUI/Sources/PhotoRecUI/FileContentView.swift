import SwiftUI

struct FileContentView: View {
    let url: URL
    @State private var content: FileContent?

    var body: some View {
        Group {
            switch content {
            case .image(let image):
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFit()
                    .accessibilityLabel("Preview of \(url.lastPathComponent)")
            case .text(let text):
                ScrollView {
                    Text(text)
                        .font(.footnote.monospaced())
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            case .media:
                MediaPreviewView(url: url)
            case .pdf:
                PDFPreviewView(url: url)
            case .unreadable:
                ContentUnavailableView(
                    "Cannot Open This File", systemImage: "exclamationmark.triangle",
                    description: Text("It may be damaged or only partly recoverable."))
            case .unsupported:
                ContentUnavailableView(
                    "No Preview", systemImage: "doc",
                    description: Text("Recover the file to open it in another app."))
            case nil:
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: url) {
            content = nil
            content = await FileContent.load(url)
        }
    }
}
