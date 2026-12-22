import SwiftUI

struct InternalDiskBanner: View {
    var body: some View {
        Label {
            Text("This is your Mac's internal disk. Lost files here can be overwritten just by using the Mac, so save anything recovered to another drive.")
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(PhotoRecDesign.sectionSpacing)
        .background(Color.orange.opacity(0.15))
        .accessibilityElement(children: .combine)
    }
}
