import SwiftUI

struct SearchProgressView: View {
    @Environment(TestDiskModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: PhotoRecDesign.sectionSpacing) {
            ProgressView(value: model.searchProgress) {
                Text("Searching for lost partitions")
            } currentValueLabel: {
                Text(model.searchProgress, format: .percent.precision(.fractionLength(1)))
                    .monospacedDigit()
            }
            if model.foundSoFar.isEmpty {
                Text("Nothing found yet. A large disk can take hours.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(model.foundSoFar) { found in
                    LabeledContent {
                        Text("\(Int64(found.size), format: .byteCount(style: .file)), sector \(found.offset / UInt64(max(model.sectorSize, 1)))")
                            .monospacedDigit()
                    } label: {
                        Text("\(found.filesystem) \(found.label)")
                        if !found.fits {
                            Label("Ends past the disk, so it cannot be used", systemImage: "exclamationmark.triangle")
                        }
                    }
                }
            }
            Button(model.foundSoFar.contains(where: \.fits) ? "Stop and Use These" : "Stop Search") {
                model.stopSearch()
            }
        }
    }
}
