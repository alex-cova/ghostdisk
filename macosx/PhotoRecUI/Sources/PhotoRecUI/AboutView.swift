import SwiftUI

struct AboutView: View {
    @Environment(RecoveryModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: PhotoRecDesign.sectionSpacing) {
            Text("GhostDisk \(model.version)")
                .font(.title2.bold())
            Text("Data Recovery Utility, \(model.releaseDate)")
                .foregroundStyle(.secondary)
            Text("Powered by PhotoRec and TestDisk.")
                .foregroundStyle(.secondary)
            Text("Copyright (C) Christophe GRENIER")
            if let website = PhotoRecLinks.website {
                Link("https://www.cgsecurity.org/", destination: website)
            }
            Divider()
            Text("GhostDisk is free software: you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation, either version 2 of the License, or (at your option) any later version.")
            Text("GhostDisk is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the GNU General Public License for more details.")
            Text("You should have received a copy of the GNU General Public License along with GhostDisk. If not, see https://www.gnu.org/licenses/.")
            Button("Third-Party Licenses…", action: showLicenses)
            if !model.logPath.isEmpty {
                Text("Log: \(model.logPath)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            HStack {
                Spacer()
                Button("Close", action: close)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding()
        .frame(minWidth: PhotoRecDesign.aboutMinWidth, minHeight: PhotoRecDesign.aboutMinHeight)
    }

    private func close() {
        dismiss()
    }

    private func showLicenses() {
        openWindow(id: "licenses")
    }
}

#Preview {
    AboutView()
        .environment(RecoveryModel())
}
