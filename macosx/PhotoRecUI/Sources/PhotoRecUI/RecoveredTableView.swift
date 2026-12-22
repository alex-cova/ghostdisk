import AppKit
import SwiftUI

struct RecoveredTableView: View {
    @Environment(RecoveryModel.self) private var model

    var body: some View {
        @Bindable var list = model.recovered
        Table(list.visible, selection: $list.selection) {
            TableColumn("Name") { file in
                Label(file.name, systemImage: RecoveryCategory.matching(file.type).symbol).lineLimit(1)
            }
            TableColumn("Type") { file in
                Text(file.type).foregroundStyle(.secondary)
            }
            .width(60)
            TableColumn("Size") { file in
                Text(file.size, format: .byteCount(style: .file))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .width(90)
        }
        .contextMenu(forSelectionType: URL.self) { urls in
            if !urls.isEmpty {
                Button("Show in Finder", systemImage: "folder") {
                    NSWorkspace.shared.activateFileViewerSelecting(Array(urls))
                }
            }
        } primaryAction: { urls in
            urls.forEach { NSWorkspace.shared.open($0) }
        }
        .overlay {
            if list.files.isEmpty {
                if model.isRecovering {
                    ProgressView("Waiting for the first file\u{2026}")
                } else {
                    ContentUnavailableView(
                        "Nothing Recovered", systemImage: "doc.questionmark",
                        description: Text("Try other file types, or search the whole partition under Scan options."))
                }
            }
        }
    }
}
