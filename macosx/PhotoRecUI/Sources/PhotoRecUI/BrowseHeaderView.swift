import SwiftUI

struct BrowseHeaderView: View {
    @Environment(TestDiskModel.self) private var model

    var body: some View {
        @Bindable var model = model
        VStack(spacing: PhotoRecDesign.rowSpacing) {
            HStack {
                Picker("Partition", selection: $model.selectedPartitionID) {
                    ForEach(model.partitions) { partition in
                        Text(title(partition)).tag(Optional(partition.id))
                    }
                }
                .frame(maxWidth: PhotoRecDesign.pickerMaxWidth)
                .disabled(model.partitions.isEmpty || model.isWorking)
                Menu("Find Lost Partitions", systemImage: "magnifyingglass") {
                    Button("Quick Search") { model.startSearch(deep: false) }
                    Button("Deeper Search (slow)") { model.startSearch(deep: true) }
                }
                .fixedSize()
                .disabled(model.selectedDisk == nil || model.isWorking)
                Spacer()
                Toggle("Show deleted", isOn: $model.includeDeleted)
                    .disabled(model.isWorking)
            }
            HStack {
                Button("Back", systemImage: "chevron.left") { model.leaveDirectory() }
                    .labelStyle(.iconOnly)
                    .keyboardShortcut(.upArrow, modifiers: .command)
                    .help("Back to the enclosing folder")
                    .disabled(!model.showFiles || model.currentDirectory == "/" || model.isWorking)
                Text(model.currentDirectory)
                    .lineLimit(1)
                    .truncationMode(.head)
                    .textSelection(.enabled)
                Spacer()
                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    TextField("Filter names or use regex", text: $model.nameFilter)
                        .textFieldStyle(.plain)
                    if !model.nameFilter.isEmpty {
                        Button("Clear filter", systemImage: "xmark.circle.fill") {
                            model.nameFilter = ""
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .frame(maxWidth: PhotoRecDesign.filterMaxWidth)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: PhotoRecDesign.cornerRadius))
                .disabled(!model.showFiles || model.isWorking)
            }
            if !model.isNameFilterValid {
                Label("That is not a valid regular expression.", systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .padding(PhotoRecDesign.sectionSpacing)
        .onChange(of: model.selectedPartitionID) { _, id in
            model.selectPartition(id: id)
        }
        .onChange(of: model.includeDeleted) { _, _ in
            if model.showFiles { model.listFiles() }
        }
    }

    private func title(_ partition: TestDiskPartitionRow) -> String {
        let name = partition.label.isEmpty ? partition.filesystem : "\(partition.label), \(partition.filesystem)"
        let size = Int64(partition.size).formatted(.byteCount(style: .file))
        return "\(name.isEmpty ? partition.typeName : name) (\(size))"
    }
}
