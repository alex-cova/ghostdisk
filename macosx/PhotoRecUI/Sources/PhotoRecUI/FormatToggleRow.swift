import SwiftUI

struct FormatToggleRow: View {
    @Bindable var format: FormatRow
    @Environment(RecoveryModel.self) private var model

    var body: some View {
        Toggle(isOn: $format.enabled) {
            HStack {
                Text(format.extensionName.isEmpty ? "none" : format.extensionName)
                    .font(.body.monospaced())
                    .frame(width: PhotoRecDesign.formatExtensionWidth, alignment: .leading)
                Text(format.description)
            }
        }
        .disabled(model.isRecovering)
        .onChange(of: format.enabled) { _, enabled in
            persistEnabled(enabled)
        }
    }

    private func persistEnabled(_ enabled: Bool) {
        model.setFormatEnabled(format.id, enabled)
    }
}

#Preview {
    FormatToggleRow(
        format: FormatRow(
            id: 0,
            extensionName: "jpg",
            description: "JPG picture",
            enabled: true,
            enableByDefault: true
        )
    )
    .environment(RecoveryModel())
    .padding()
}
