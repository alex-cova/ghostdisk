import SwiftUI

struct ScanResultsView: View {
    @Environment(RecoveryModel.self) private var model
    @AppStorage("showPreview") private var showPreview = true
    @AppStorage("showScanMap") private var showScanMap = true

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: PhotoRecDesign.rowSpacing) {
                HStack {
                    if let symbol = model.phase.symbol {
                        Label(model.phase.title, systemImage: symbol)
                    } else {
                        ProgressView().controlSize(.small)
                        Text(model.findingOffset && model.phase == .scanning ? "Detecting block size" : model.phase.title)
                        Text(model.progress, format: .percent.precision(.fractionLength(1)))
                            .monospacedDigit()
                    }
                    Spacer()
                    Text("^[\(model.recovered.files.count) file](inflect: true) recovered")
                    Text(model.recovered.totalBytes, format: .byteCount(style: .file))
                        .foregroundStyle(.secondary)
                }
                .font(.title3.weight(.semibold))
                .monospacedDigit()
                if model.isRecovering {
                    ProgressView(value: model.progress)
                        .accessibilityLabel("Current pass")
                }
                HStack {
                    Button {
                        showScanMap.toggle()
                    } label: {
                        Label(model.isRecovering ? "Scan dashboard" : "Recovery report",
                              systemImage: showScanMap ? "chevron.down" : "chevron.right")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityValue(showScanMap ? "Expanded" : "Collapsed")
                    .help(showScanMap ? "Hide statistics and block map" : "Show statistics and block map")
                    if !model.isRecovering {
                        Text(model.monitor.elapsed, format: .time(pattern: .hourMinuteSecond))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("Duration \(model.monitor.elapsed.formatted())")
                    }
                    Spacer()
                    filterPicker
                }
                if showScanMap {
                    ScanMonitorView()
                }
            }
            .padding(PhotoRecDesign.sectionSpacing)
            Divider()
            RecoveredTableView()
                .frame(minWidth: PhotoRecDesign.fileListMinWidth, maxWidth: .infinity, maxHeight: .infinity)
                .inspector(isPresented: $showPreview) {
                    RecoveredPreviewPane()
                        .inspectorColumnWidth(min: PhotoRecDesign.previewMinWidth, ideal: PhotoRecDesign.previewIdealWidth, max: 520)
                }
        }
    }

    private var filterPicker: some View {
        @Bindable var list = model.recovered
        return Picker("Show", selection: $list.filter) {
            Text("All files").tag(RecoveredList.Filter.all)
            Section("Categories") {
                ForEach(list.statistics) { row in
                    Text("\(row.category.rawValue) (\(row.count))")
                        .tag(RecoveredList.Filter.category(row.category))
                        .disabled(row.count == 0)
                }
            }
            Section("Extensions") {
                ForEach(list.types, id: \.type) { item in
                    Text("\(item.type.isEmpty ? "No extension" : item.type) (\(item.count))")
                        .tag(RecoveredList.Filter.fileType(item.type))
                }
            }
        }
        .frame(maxWidth: PhotoRecDesign.filterMaxWidth)
    }
}
