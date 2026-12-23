import SwiftUI

/// A capsule button that shows whether it is selected.
struct FilterChip: View {
    let title: String
    let symbol: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: isOn ? "checkmark" : symbol)
                    .accessibilityHidden(true)
                Text(title).lineLimit(1)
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
