import SwiftUI

struct BrowseView: View {
    @Environment(TestDiskModel.self) private var model
    let openScan: () -> Void
    @AppStorage("showPreview") private var showPreview = true

    var body: some View {
        VStack(spacing: 0) {
            if model.selectedDisk == nil {
                DiskPrompt(screen: .browse)
            } else {
                BrowseHeaderView()
                Divider()
                browser
            }
            Divider()
            BrowseActionBar()
        }
        .task(id: "\(model.listingKey)|\(model.isEngineBusy)") {
            model.listFilesIfNeeded()
        }
    }

    private var browser: some View {
        content
            .frame(minWidth: PhotoRecDesign.fileListMinWidth, maxWidth: .infinity, maxHeight: .infinity)
            .inspector(isPresented: Binding(
                get: { showPreview && model.showFiles && !model.isSearching },
                set: { if model.showFiles && !model.isSearching { showPreview = $0 } }
            )) {
                FilePreviewPane()
                    .inspectorColumnWidth(min: PhotoRecDesign.previewMinWidth, ideal: PhotoRecDesign.previewIdealWidth, max: 520)
            }
    }

    @ViewBuilder private var content: some View {
        if model.isSearching {
            ScrollView {
                SearchProgressView().padding()
            }
        } else if model.showFiles {
            FileTableView()
                .disabled(model.isWorking && !model.isCopying)
                .overlay {
                    if model.visibleFiles.isEmpty {
                        if model.nameFilter.isEmpty {
                            ContentUnavailableView("Empty Folder", systemImage: "folder")
                        } else {
                            ContentUnavailableView {
                                Label(model.isNameFilterValid ? "No Matches" : "Invalid Filter", systemImage: "magnifyingglass")
                            } description: {
                                Text(model.isNameFilterValid ? "No names in this folder match your filter." : "Check your regular expression.")
                            } actions: {
                                Button("Clear Filter") { model.nameFilter = "" }
                            }
                        }
                    }
                }
        } else if model.isWorking {
            ProgressView(model.statusMessage)
        } else {
            ContentUnavailableView {
                Label("No Files to Show", systemImage: "folder.badge.questionmark")
            } description: {
                Text("This disk's folders could not be read. Search for lost partitions, or use Recover Files.")
            } actions: {
                Button("Quick Search") { model.startSearch(deep: false) }
                    .buttonStyle(.glassProminent)
                    .controlSize(.large)
                Button("Recover Files Instead", action: openScan)
            }
        }
    }
}
