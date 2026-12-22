import SwiftUI

struct FileTableView: View {
    @Environment(TestDiskModel.self) private var model
    @AppStorage("showPreview") private var showPreview = true

    var body: some View {
        @Bindable var model = model
        Table(model.visibleFiles, selection: $model.selectedFileIDs) {
            TableColumn("Name") { row in
                Label(row.name, systemImage: row.isDirectory ? "folder.fill" : RecoveryCategory.matching((row.name as NSString).pathExtension.lowercased()).symbol)
                    .foregroundStyle(row.isDeleted ? .secondary : .primary)
                    .lineLimit(1)
            }
            TableColumn("Size") { row in
                if !row.isDirectory {
                    Text(Int64(row.size), format: .byteCount(style: .file))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            .width(90)
            TableColumn("") { row in
                if row.isDeleted {
                    Text("Deleted").foregroundStyle(.secondary)
                }
            }
            .width(60)
        }
        .contextMenu(forSelectionType: String.self) { ids in
            if !ids.isEmpty {
                Button("Recover\u{2026}", systemImage: "square.and.arrow.down") {
                    model.selectedFileIDs = ids
                    model.recoverSelected()
                }
            }
        } primaryAction: { ids in
            if ids.count == 1, let row = model.files.first(where: { ids.contains($0.id) }) {
                model.openFile(row)
            }
        }
        .task(id: "\(showPreview) \(model.selectedFileIDs.sorted())") {
            // A hidden preview reads nothing from the disk.
            guard showPreview else {
                model.clearPreview()
                return
            }
            // Let arrow keys move on before reading anything from the disk.
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            // Not tied to this task: a read in progress must finish.
            Task { await model.previewSelection() }
        }
    }
}
