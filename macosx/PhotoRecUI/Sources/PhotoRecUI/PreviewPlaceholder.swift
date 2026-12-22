import SwiftUI

struct PreviewPlaceholder: View {
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "doc.text.magnifyingglass")
                .font(.largeTitle)
                .symbolRenderingMode(.hierarchical)
                .accessibilityHidden(true)
            Text("Select a file to preview")
                .font(.callout)
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(Color(nsColor: .secondaryLabelColor))
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
