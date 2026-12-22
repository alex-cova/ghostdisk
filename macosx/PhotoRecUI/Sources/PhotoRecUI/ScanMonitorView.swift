import SwiftUI

struct ScanMonitorView: View {
    @Environment(RecoveryModel.self) private var model

    var body: some View {
        let monitor = model.monitor
        VStack(alignment: .leading, spacing: PhotoRecDesign.rowSpacing) {
            HStack(spacing: PhotoRecDesign.sectionSpacing) {
                RecoveryChart(list: model.recovered)
                    .frame(maxWidth: .infinity)
                Divider().frame(height: 130)
                VStack(alignment: .leading, spacing: PhotoRecDesign.rowSpacing) {
                    BlockMapView(blocks: monitor.blocks)
                    HStack {
                        legend("Unread", style: .quaternary)
                        legend("Read", style: Color.accentColor.opacity(0.35))
                        legend("Files", style: Color.accentColor)
                    }
                    .font(.footnote)
                    if monitor.total > 0 {
                        Text("Each square is \(Int64(monitor.total / UInt64(ScanMonitor.blockCount)), format: .byteCount(style: .file))")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity)
            }
            if monitor.isRunning {
                Grid(alignment: .leading, horizontalSpacing: PhotoRecDesign.contentPadding, verticalSpacing: 2) {
                    GridRow {
                        Text("Position")
                        Text("Sector")
                        Text("Speed")
                        Text("Elapsed")
                        Text("Time left")
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    GridRow {
                        Text("\(Int64(monitor.position), format: .byteCount(style: .file)) of \(Int64(monitor.total), format: .byteCount(style: .file))")
                        Text("\(monitor.position / monitor.sectorSize)")
                        Text(monitor.speed > 0 ? "\(Int64(monitor.speed).formatted(.byteCount(style: .file)))/s" : "-")
                        Text(monitor.elapsed, format: .time(pattern: .hourMinuteSecond))
                        Text(monitor.remaining?.formatted(.units(allowed: [.days, .hours, .minutes], width: .abbreviated)) ?? "-")
                    }
                    .monospacedDigit()
                }
            }
            if monitor.isRunning && monitor.stalled >= 5 {
                Label("No progress for \(monitor.stalled) s. The drive is slow or has damaged sectors.",
                      systemImage: "exclamationmark.triangle")
                    .font(.footnote)
            }
        }
    }

    private func legend(_ title: LocalizedStringKey, style: some ShapeStyle) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 1)
                .fill(style)
                .frame(width: 9, height: 9)
            Text(title)
        }
    }
}
