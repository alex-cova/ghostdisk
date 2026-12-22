import SwiftUI

struct RepairExpertGroup: View {
    @Environment(TestDiskModel.self) private var model
    @State private var isExpanded = false

    var body: some View {
        @Bindable var model = model
        DisclosureGroup("Expert settings", isExpanded: $isExpanded) {
            TextField("Cylinders", value: $model.cylinders, format: .number)
            TextField("Heads", value: $model.heads, format: .number)
            TextField("Sectors", value: $model.sectors, format: .number)
            TextField("Sector size", value: $model.sectorSize, format: .number)
            LabeledContent("Disk geometry") {
                Button("Apply") { model.applyGeometry() }
            }
            Toggle("Dump sectors to the log", isOn: $model.dump)
            Toggle("Align partitions", isOn: $model.align)
            Toggle("Expert mode", isOn: $model.expert)
        }
        .disabled(model.isWorking)
        .onChange(of: [model.dump, model.align, model.expert]) { _, _ in
            model.applyOptions()
        }
    }
}
