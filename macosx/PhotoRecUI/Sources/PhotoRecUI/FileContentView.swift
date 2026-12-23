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
            case .hex:
                HexView(url: url)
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
