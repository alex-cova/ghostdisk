import SwiftUI

struct RecoveryFilterView: View {
    @Environment(RecoveryModel.self) private var model
    /// The size as typed. A formatted number field saves only on Return or when it
    /// loses focus, so a scan started right after typing would use the old size.
    @State private var sizeText = ""

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: PhotoRecDesign.rowSpacing) {
            Text("File types").font(.title3.weight(.semibold))
            ViewThatFits(in: .horizontal) {
                HStack {
                    presets
                    Spacer()
                }
                .fixedSize(horizontal: true, vertical: false)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], alignment: .leading) {
                    presets
                }
            }
            TextField("Extensions", text: $model.keepExtensions,
                      prompt: Text("Enter extensions, for example jpg, png"), axis: .vertical)
                .lineLimit(1...3)
                .textFieldStyle(.roundedBorder)
                .controlSize(.large)
            HStack {
                Text(FileTypeFilter.parse(model.keepExtensions).isEmpty
                    ? "Keeps every type selected in File Formats."
                    : "GhostDisk deletes recovered copies of other types immediately. Original names are lost.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("File Formats\u{2026}") { model.showFormats = true }
                    .disabled(!FileTypeFilter.parse(model.keepExtensions).isEmpty)
                    .help("Clear the extensions field to choose format families.")
            }
            IgnoreFilterView()
            Toggle("Skip small files, such as icons and thumbnails", isOn: $model.skipSmallFiles)
            if model.skipSmallFiles {
                HStack {
                    Text("Smaller than")
                    TextField("Size", text: $sizeText)
                        .onAppear { sizeText = model.minimumSize.formatted(.number) }
                        .onChange(of: sizeText) {
                            model.minimumSize = (try? Double(sizeText, format: .number)) ?? 0
                        }
                        .labelsHidden()
                        .multilineTextAlignment(.trailing)
                        .frame(width: PhotoRecDesign.presetMinWidth)
                    Picker("Unit", selection: $model.minimumSizeUnit) {
                        ForEach(SizeUnit.allCases) { unit in
                            Text(unit.rawValue).tag(unit)
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                Text("Smaller files are deleted as they are found, including small documents and photos.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var presets: some View {
        ForEach(FileTypePreset.allCases) { preset in
            FilterChip(title: preset.rawValue, symbol: preset.symbol,
                       isOn: preset.isSelected(in: model.keepExtensions)) {
                model.keepExtensions = preset.toggled(in: model.keepExtensions)
            }
        }
    }
}
