import SwiftUI

struct ScanActionBar: View {
    @Environment(RecoveryModel.self) private var model

    var body: some View {
        HStack {
            if model.isRefreshing || model.isCheckingDestination {
                ProgressView().controlSize(.small)
            }
            Text(model.isCheckingDestination ? "Checking destination…" : model.statusMessage)
                .lineLimit(2)
                .foregroundStyle(.secondary)
            Spacer()
            if model.recoveredFolderURL != nil {
                Button("Show in Finder") { model.revealRecoveredFiles() }
            }
            if model.isRecovering {
                Button(model.phase == .stopping ? "Stopping\u{2026}" : "Stop", role: .cancel) { model.stopRecovery() }
                    .disabled(model.phase == .stopping)
            } else if model.isShowingResults {
                Button("New Scan", systemImage: "plus") { model.newScan() }
                    .buttonStyle(.glassProminent)
                    .controlSize(.large)
            } else if model.selectedDevice != nil && !model.partitions.isEmpty && model.destinationURL == nil {
                Button("Choose Destination…") { model.chooseDestinationPanel() }
                    .buttonStyle(.glassProminent)
                    .controlSize(.large)
                    .disabled(model.isRefreshing)
            } else if model.selectedDevice != nil {
                Button("Start Scan", systemImage: "play.fill") { model.requestStartRecovery() }
                    .buttonStyle(.glassProminent)
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!model.canStartRecovery)
            }
        }
        .padding(PhotoRecDesign.sectionSpacing)
    }
}
