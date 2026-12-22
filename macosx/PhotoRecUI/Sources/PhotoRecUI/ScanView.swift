import SwiftUI

struct ScanView: View {
    @Environment(RecoveryModel.self) private var model

    var source: DiskDescription?

    var body: some View {
        VStack(spacing: 0) {
            if model.isShowingResults {
                ScanResultsView()
            } else if model.selectedDevice == nil {
                DiskPrompt(screen: .scan)
            } else {
                ScrollView {
                    ScanSetupSections(source: source)
                        .frame(maxWidth: 790)
                        .padding(28)
                        .frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            Divider()
            ScanActionBar()
        }
    }
}
