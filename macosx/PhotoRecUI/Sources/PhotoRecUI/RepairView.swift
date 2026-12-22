import SwiftUI

struct RepairView: View {
    @Environment(TestDiskModel.self) private var model
    let openBrowse: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            if model.selectedDisk == nil {
                DiskPrompt(screen: .repair)
            } else {
                repairForm
            }
            Divider()
            statusBar
        }
    }

    private var repairForm: some View {
        @Bindable var model = model
        return Form {
            Section {
                Label {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(model.selectedDisk?.shortTitle ?? "Disk")
                            .font(.title2.weight(.semibold))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text("Recover important files before changing the partition table.")
                            .foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.title)
                        .foregroundStyle(.orange)
                }
            }
            if model.isSearching {
                Section { SearchProgressView() }
            }
            RepairPartitionsSection()
            RepairActionsSection(openBrowse: openBrowse)
            Section {
                RepairExpertGroup()
                LogPanel(lines: model.logLines, isExpanded: $model.showLog)
            }
        }
        .formStyle(.grouped)
    }

    private var statusBar: some View {
        HStack {
            if model.isWorking {
                ProgressView().controlSize(.small)
            }
            Text(model.statusMessage)
                .lineLimit(2)
                .foregroundStyle(.secondary)
            Spacer()
            if model.isImaging {
                ProgressView(value: model.imageProgress)
                    .frame(maxWidth: PhotoRecDesign.filterMaxWidth)
            }
            if model.isImaging {
                Button("Stop", role: .cancel, action: stop)
            }
        }
        .padding(PhotoRecDesign.sectionSpacing)
    }

    private func stop() {
        model.stopOperation()
    }
}
