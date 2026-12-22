import SwiftUI

struct RepairPartitionsSection: View {
    @Environment(TestDiskModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Section {
            Picker("Partition table type", selection: $model.selectedArchIndex) {
                ForEach(model.architectures) { arch in
                    Text(arch.title).tag(arch.id)
                }
            }
            .help(model.architectures.first { $0.id == model.selectedArchIndex }?.detail ?? "")
            .onChange(of: model.selectedArchIndex) { _, index in
                model.setArchitecture(index)
            }
            if model.partitions.isEmpty {
                Text("No partitions yet. Run a search.")
                    .foregroundStyle(.secondary)
            } else {
                Table(model.partitions, selection: $model.selectedPartitionID) {
                    TableColumn("#") { row in Text(row.order == 255 ? "" : "\(row.order)") }
                        .width(24)
                    TableColumn("File system") { row in
                        Text(row.filesystem.isEmpty ? row.typeName : row.filesystem)
                    }
                    TableColumn("Label") { row in Text(row.label) }
                    TableColumn("Size") { row in
                        Text(Int64(row.size), format: .byteCount(style: .file))
                    }
                    TableColumn("Starts at") { row in
                        Text(Int64(row.offset), format: .byteCount(style: .file))
                    }
                }
                .frame(height: tableHeight)
                .onChange(of: model.selectedPartitionID) { _, id in
                    model.selectPartition(id: id)
                }
            }
            if model.selectedPartition != nil {
                Picker("Status", selection: $model.selectedPartitionStatus) {
                    Text("Deleted").tag(0)
                    Text("Primary").tag(1)
                    Text("Bootable").tag(2)
                    Text("Logical").tag(3)
                    Text("Extended").tag(4)
                }
                .onChange(of: model.selectedPartitionStatus) { _, status in
                    model.setSelectedPartitionStatus(status)
                }
                if !model.partTypes.isEmpty {
                    Picker("Partition type", selection: $model.selectedPartType) {
                        ForEach(model.partTypes) { item in
                            Text(item.name).tag(item.value)
                        }
                    }
                    .onChange(of: model.selectedPartType) { _, value in
                        model.setSelectedPartType(value)
                    }
                }
            }
        } header: {
            HStack {
                Text("Partitions")
                Spacer()
                Menu("Search", systemImage: "magnifyingglass") {
                    Button("Read Current Table") { model.analyse() }
                    Button("Quick Search") { model.startSearch(deep: false) }
                    Button("Deeper Search (slow)") { model.startSearch(deep: true) }
                    Divider()
                    Button("Back Up Partition List") { model.backupPartitions() }
                }
                .fixedSize()
                .disabled(model.selectedDisk == nil)
            }
        } footer: {
            Text("The table type is a guess. Check it matches how the disk was formatted before writing.")
        }
        .disabled(model.isWorking)
    }

    /// Room for the header and each row, scrolling after six.
    private var tableHeight: Double {
        PhotoRecDesign.tableHeaderHeight + PhotoRecDesign.tableRowHeight * Double(min(model.partitions.count, 6))
    }
}
