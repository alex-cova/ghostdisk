import SwiftUI

struct LicensesView: View {
    @State private var query = ""
    @State private var selection: ThirdPartyComponent.ID?

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                ForEach(ThirdPartyKind.allCases) { kind in
                    let items = ThirdPartyCatalog.components(of: kind, matching: query)
                    if !items.isEmpty {
                        Section(kind.title) {
                            ForEach(items) { component in
                                LicenseSidebarRow(component: component)
                                    .tag(component.id)
                            }
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .searchable(text: $query, prompt: "Search software")
            .navigationSplitViewColumnWidth(
                min: 220,
                ideal: PhotoRecDesign.licensesSidebarWidth,
                max: 340
            )
        } detail: {
            if let component = selectedComponent {
                LicenseDetailView(component: component)
            } else if visibleComponents.isEmpty {
                ContentUnavailableView.search(text: query)
            } else {
                ContentUnavailableView(
                    "Select software",
                    systemImage: "doc.text",
                    description: Text("Choose a component to read its license.")
                )
            }
        }
        .navigationTitle("Third-Party Licenses")
        .frame(
            minWidth: PhotoRecDesign.licensesMinWidth,
            minHeight: PhotoRecDesign.licensesMinHeight
        )
        .task {
            if selection == nil {
                selection = ThirdPartyCatalog.components.first?.id
            }
        }
        .onChange(of: query) { _, _ in
            keepSelectionVisible()
        }
    }

    private var visibleComponents: [ThirdPartyComponent] {
        ThirdPartyCatalog.components(matching: query)
    }

    private var selectedComponent: ThirdPartyComponent? {
        visibleComponents.first { $0.id == selection }
    }

    private func keepSelectionVisible() {
        if selectedComponent == nil {
            selection = visibleComponents.first?.id
        }
    }
}

#Preview {
    LicensesView()
}
