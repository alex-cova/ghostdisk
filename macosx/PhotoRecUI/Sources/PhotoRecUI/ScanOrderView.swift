import SwiftUI

struct ScanOrderView: View {
    @Environment(RecoveryModel.self) private var model

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: PhotoRecDesign.rowSpacing) {
            Picker("Scan order", selection: $model.scanOrder) {
                ForEach(ScanOrder.allCases) { order in
                    Text(order.rawValue).tag(order)
                }
            }
            .pickerStyle(.segmented)
            switch model.scanOrder {
            case .beginning:
                EmptyView()
            case .position:
                HStack {
                    Slider(value: $model.scanStartPercent, in: 0...99) { Text("Start at") }
                    Text(model.scanStartPercent / 100, format: .percent.precision(.fractionLength(0)))
                        .monospacedDigit()
                }
                BlockMapView(blocks: blocks) { index in
                    model.scanStartPercent = min(99, Double(index) / Double(ScanMonitor.blockCount) * 100)
                }
                note("Click the map to choose where to start. The scan reads to the end, then comes back for the beginning. A file that crosses the starting point may be broken.")
            case .random:
                note("Reads pieces of the partition in random order, so you see files from all over it early on. A file that crosses from one piece to another may be broken.")
            }
        }
    }

    /// The part read first is highlighted.
    private var blocks: [ScanMonitor.Block] {
        let start = Int((model.scanStartPercent / 100 * Double(ScanMonitor.blockCount)).rounded())
        return (0..<ScanMonitor.blockCount).map { $0 < start ? .waiting : .scanned }
    }

    private func note(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(.secondary)
    }
}

#Preview {
    ScanOrderView()
        .environment(RecoveryModel())
        .padding()
}
