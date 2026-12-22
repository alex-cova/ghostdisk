import AppKit
import SwiftUI

struct LogPanel: View {
    let lines: [LogLine]
    @Binding var isExpanded: Bool

    var body: some View {
        DisclosureGroup("Log", isExpanded: $isExpanded) {
            VStack(alignment: .trailing) {
                Button("Copy Log", systemImage: "doc.on.doc", action: copy)
                    .disabled(lines.isEmpty)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(lines) { line in
                            Text(line.text)
                                .font(.footnote.monospaced())
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .frame(height: PhotoRecDesign.logMaxHeight)
            }
        }
    }

    private func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lines.map(\.text).joined(separator: "\n"), forType: .string)
    }
}
