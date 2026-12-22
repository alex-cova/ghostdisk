import AppKit
import SwiftUI

struct LicenseDetailView: View {
    let component: ThirdPartyComponent
    @State private var licenseText = ""

    var body: some View {
        VStack(alignment: .leading, spacing: PhotoRecDesign.sectionSpacing) {
            Text(component.name)
                .font(.title2.bold())
            Text(component.licenseName)
                .foregroundStyle(.secondary)
            Text(component.summary)
            if let homepage = component.homepage {
                Link(homepage.absoluteString, destination: homepage)
            }
            Divider()
            HStack {
                Text("License text")
                    .font(.headline)
                Spacer()
                Button("Copy License", systemImage: "doc.on.doc", action: copyLicense)
                    .disabled(licenseText.isEmpty)
            }
            ScrollView {
                Text(licenseText)
                    .font(.footnote.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(PhotoRecDesign.contentPadding)
        .task(id: component.id) {
            licenseText = LicenseTextStore.text(named: component.licenseFile)
        }
    }

    private func copyLicense() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(licenseText, forType: .string)
    }
}

#Preview {
    LicenseDetailView(component: ThirdPartyCatalog.components[0])
        .frame(width: 520, height: 480)
}
