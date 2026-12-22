import SwiftUI

struct FileFormatsView: View {
    @Environment(RecoveryModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var visibleFormats: [FormatRow] = []

    var body: some View {
        VStack(alignment: .leading, spacing: PhotoRecDesign.sectionSpacing) {
            Text("File Formats")
                .font(.title2.bold())
            Text("\(model.formats.filter(\.enabled).count) of \(model.formats.count) file formats selected")
                .monospacedDigit()
                .foregroundStyle(.secondary)
            TextField("Search formats", text: $query)
            if model.formats.isEmpty {
                ProgressView("Loading formats…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if visibleFormats.isEmpty {
                ContentUnavailableView.search(text: query)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(visibleFormats) { format in
                    FormatToggleRow(format: format)
                }
            }
            HStack {
                Button("Deselect All", action: resetFormats)
                Button("Restore Defaults", action: restoreFormats)
                Spacer()
                Button("Done", action: saveAndDismiss)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding()
        .frame(minWidth: PhotoRecDesign.formatsMinWidth, minHeight: PhotoRecDesign.formatsMinHeight)
        .task {
            model.reloadFormats()
            refreshVisibleFormats()
        }
        .onChange(of: query) { _, _ in
            refreshVisibleFormats()
        }
        .onChange(of: model.formatsRevision) { _, _ in
            refreshVisibleFormats()
        }
    }

    private func refreshVisibleFormats() {
        visibleFormats = model.formats(matching: query)
    }

    private func resetFormats() {
        model.clearFormats()
        refreshVisibleFormats()
    }

    private func restoreFormats() {
        model.restoreDefaultFormats()
        refreshVisibleFormats()
    }

    private func saveAndDismiss() {
        model.saveFormats()
        dismiss()
    }
}

#Preview {
    FileFormatsView()
        .environment(RecoveryModel())
}
