import SwiftUI

struct RecoveryChart: View {
    let list: RecoveredList

    var body: some View {
        let total = max(list.files.count, 1)
        VStack(spacing: 2) {
            ForEach(list.statistics) { row in
                let filter = RecoveredList.Filter.category(row.category)
                let selected = list.filter == filter
                Button {
                    list.filter = selected ? .all : filter
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark")
                            .opacity(selected ? 1 : 0)
                            .accessibilityHidden(true)
                        Text(row.category.rawValue)
                            .frame(width: 74, alignment: .leading)
                        GeometryReader { proxy in
                            Capsule()
                                .fill(.quaternary)
                                .overlay(alignment: .leading) {
                                    if row.count > 0 {
                                        Capsule()
                                            .fill(Color.accentColor)
                                            .frame(width: max(2, proxy.size.width * CGFloat(row.count) / CGFloat(total)))
                                    }
                                }
                        }
                        .frame(height: 7)
                        Text(row.count, format: .number)
                            .monospacedDigit()
                            .frame(minWidth: 44, alignment: .trailing)
                    }
                    .padding(.horizontal, 4)
                    .frame(minHeight: 21)
                    .background(Color.accentColor.opacity(selected ? 0.14 : 0), in: RoundedRectangle(cornerRadius: 5))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(row.count == 0)
                .help(selected ? "Show all files" : "Show only \(row.category.rawValue.lowercased())")
                .accessibilityLabel(row.category.rawValue)
                .accessibilityValue("^[\(row.count) file](inflect: true)")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .font(.callout)
    }
}
