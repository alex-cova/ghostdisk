import SwiftUI

struct LicenseSidebarRow: View {
    let component: ThirdPartyComponent

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(component.name)
            Text(component.licenseName)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    LicenseSidebarRow(component: ThirdPartyCatalog.components[0])
        .padding()
}
