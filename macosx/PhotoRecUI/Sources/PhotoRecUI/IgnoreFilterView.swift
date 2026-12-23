import SwiftUI

struct IgnoreFilterView: View {
    @Environment(RecoveryModel.self) private var model
    @State private var isNaming = false
    @State private var newName = ""

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: PhotoRecDesign.rowSpacing) {
            Text("Ignore files").font(.headline)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150))], alignment: .leading) {
                ForEach(IgnoreSet.builtIn) { set in
                    chip(set, symbol: "nosign")
                }
                ForEach(model.customIgnoreSets) { set in
                    chip(set, symbol: "person")
                        .contextMenu {
                            Button("Delete Set", role: .destructive) { model.deleteIgnoreSet(set) }
                        }
                        .accessibilityAction(named: "Delete Set") { model.deleteIgnoreSet(set) }
                }
            }
            HStack {
                TextField("Extensions to ignore", text: $model.ignoreExtensions,
                          prompt: Text("Also ignore, for example tmp, log"), axis: .vertical)
                    .labelsHidden()
                    .lineLimit(1...3)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.large)
                Button("Save as Set\u{2026}") {
                    newName = ""
                    isNaming = true
                }
                .disabled(FileTypeFilter.parse(model.ignoreExtensions).isEmpty)
            }
            Text(summary)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .alert("Name this set", isPresented: $isNaming) {
            TextField("Name", text: $newName)
            Button("Cancel", role: .cancel) {}
            Button("Save") { model.saveIgnoreSet(named: newName) }
        } message: {
            Text("Saved sets appear with the presets. Control-click one to delete it.")
        }
    }

    private var summary: String {
        let ignored = model.ignoredExtensions.sorted()
        return ignored.isEmpty
            ? "Nothing is ignored."
            : "GhostDisk deletes recovered copies of these types immediately: \(ignored.joined(separator: ", "))."
    }

    private func chip(_ set: IgnoreSet, symbol: String) -> some View {
        FilterChip(title: set.name, symbol: symbol, isOn: model.activeIgnoreSets.contains(set.id)) {
            model.toggleIgnoreSet(set)
        }
        .help(set.extensions)
    }
}

#Preview {
    IgnoreFilterView()
        .environment(RecoveryModel())
        .padding()
}
