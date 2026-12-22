import SwiftUI

struct RecoveryFilterView: View {
    @Environment(RecoveryModel.self) private var model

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
            Toggle("Skip small files, such as icons and thumbnails", isOn: $model.skipSmallFiles)
            if model.skipSmallFiles {
                HStack {
                    Text("Smaller than")
                    TextField("Size", value: $model.minimumSize, format: .number)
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
            let isOn = model.keepExtensions == preset.extensions
            Button {
                model.keepExtensions = preset.extensions
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: isOn ? "checkmark" : preset.symbol)
                        .accessibilityHidden(true)
                    Text(preset.rawValue).lineLimit(1)
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .foregroundStyle(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                .background(isOn ? Color.accentColor.opacity(0.14) : Color.secondary.opacity(0.09), in: Capsule())
                .overlay {
                    if isOn { Capsule().strokeBorder(.tint, lineWidth: 1) }
                }
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isOn ? .isSelected : [])
        }
    }
}
