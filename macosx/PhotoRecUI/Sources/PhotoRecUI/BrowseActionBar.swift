import SwiftUI

struct BrowseActionBar: View {
    @Environment(TestDiskModel.self) private var model

    var body: some View {
        HStack {
            if model.isCopying {
                ProgressView()
                    .controlSize(.small)
                Text("Recovered ^[\(model.copiedCount) file](inflect: true), \(model.copiedBytes, format: .byteCount(style: .file))")
                    .monospacedDigit()
                Spacer()
                Button("Stop", role: .cancel) { model.stopOperation() }
            } else {
                Text(model.statusMessage)
                    .lineLimit(2)
                    .foregroundStyle(.secondary)
                Spacer()
                if model.copiedFolderURL != nil {
                    Button("Show in Finder") { model.revealCopiedFiles() }
                }
                if model.showFiles && !model.isSearching {
                    if !model.nameFilter.isEmpty {
                        Button("Recover All Matches\u{2026}") { model.copyMatchingFiles() }
                            .help("Includes matching files in subfolders")
                            .disabled(!model.isNameFilterValid)
                    } else {
                        Button("Recover This Folder\u{2026}") { model.copyAllFiles() }
                            .help("Everything listed here, including subfolders")
                    }
                    Button("Recover Selected\u{2026}") { model.recoverSelected() }
                        .buttonStyle(.glassProminent)
                        .controlSize(.large)
                        .disabled(model.selectedRows.isEmpty)
                }
            }
        }
        .disabled(model.isWorking && !model.isCopying)
        .padding(PhotoRecDesign.sectionSpacing)
    }
}
