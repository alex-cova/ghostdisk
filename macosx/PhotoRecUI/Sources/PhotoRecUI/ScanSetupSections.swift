import SwiftUI

struct ScanSetupSections: View {
    @Environment(RecoveryModel.self) private var model
    @State private var showOptions = false
    let source: DiskDescription?

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 20) {
            if let disk = model.disks.first(where: { $0.id == model.selectedDiskID }) {
                HStack(spacing: 16) {
                    Image(systemName: source?.kind.symbol ?? "externaldrive")
                        .resizable()
                        .scaledToFit()
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(.tint)
                        .frame(width: 56, height: 56)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(source?.name ?? disk.shortTitle)
                            .font(.largeTitle.bold())
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text(disk.sizeSummary)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .help(disk.device)
                }
            }
            if model.partitions.isEmpty {
                Text(model.isRefreshing ? "Reading partitions…" : "No partitions found. Try searching for lost partitions in Browse Files.")
                    .foregroundStyle(.secondary)
            } else {
                Picker("Scan", selection: $model.selectedPartitionID) {
                    ForEach(model.partitions) { partition in
                        Text(title(partition)).tag(Optional(partition.id))
                    }
                }
                .controlSize(.large)
                .onChange(of: model.selectedPartitionID) { _, id in
                    model.selectPartition(id: id)
                }
            }
            Divider()
            RecoveryFilterView()
            Divider()
            VStack(alignment: .leading, spacing: 12) {
                Text("Save recovered files to").font(.title3.weight(.semibold))
                HStack(spacing: 12) {
                    Image(systemName: model.destinationURL == nil ? "folder" : "folder.fill")
                        .font(.title)
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        if let folder = model.destinationURL {
                            Text(folder.lastPathComponent).font(.headline)
                            Text(folder.path)
                                .foregroundStyle(.secondary)
                                .help(folder.path)
                        } else {
                            Text("A folder on another drive").font(.headline)
                            Text("Saving to the source can overwrite lost files.")
                                .foregroundStyle(.secondary)
                        }
                    }
                    .lineLimit(1)
                    .truncationMode(.middle)
                    Spacer()
                    Button(model.destinationURL == nil ? "Choose…" : "Change…") { model.chooseDestinationPanel() }
                        .controlSize(.large)
                        .accessibilityLabel("Choose destination folder")
                }
                .padding(14)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 16))
                Toggle("Group recovered files into folders by extension", isOn: $model.groupByType)
            }
            Divider()
            ScanOrderView()
            DisclosureGroup("Scan options", isExpanded: $showOptions) {
                VStack(alignment: .leading, spacing: 12) {
                    Picker("File system", selection: $model.modeExt2) {
                        Text("ext2, ext3 or ext4 (Linux)").tag(true)
                        Text("Other file systems").tag(false)
                    }
                    Picker("Search", selection: $model.freeSpaceOnly) {
                        Text("Deleted files only (free space)").tag(true)
                        Text("The whole partition").tag(false)
                    }
                    .disabled(!model.freeSpaceSupported)
                }
                .padding(.top, 8)
            }
            LogPanel(lines: model.logLines, isExpanded: $model.showLog)
        }
    }

    private func title(_ partition: PartitionRow) -> String {
        let name = [partition.label, partition.filesystem].filter { !$0.isEmpty }.joined(separator: ", ")
        let size = Int64(partition.size).formatted(.byteCount(style: .file))
        return "\(name.isEmpty ? partition.typeName : name) (\(size))"
    }
}
