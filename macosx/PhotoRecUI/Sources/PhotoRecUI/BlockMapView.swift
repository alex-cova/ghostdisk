import SwiftUI

/// The partition as a grid, read left to right and top to bottom.
struct BlockMapView: View {
    let blocks: [ScanMonitor.Block]
    /// Called with the square that was clicked.
    var onSelect: ((Int) -> Void)?

    private let columns = 60

    var body: some View {
        Canvas { context, size in
            let rows = (blocks.count + columns - 1) / columns
            let width = size.width / Double(columns)
            let height = size.height / Double(rows)
            for (index, block) in blocks.enumerated() {
                let cell = CGRect(x: Double(index % columns) * width, y: Double(index / columns) * height,
                                  width: width, height: height).insetBy(dx: 1, dy: 1)
                let path = Path(roundedRect: cell, cornerRadius: 1)
                context.fill(path, with: .style(style(block)))
                if block == .reading {
                    context.stroke(path, with: .foreground, lineWidth: 2)
                }
            }
        }
        .overlay {
            if let onSelect {
                GeometryReader { geometry in
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { point in
                            let rows = (blocks.count + columns - 1) / columns
                            let column = min(max(Int(point.x / geometry.size.width * Double(columns)), 0), columns - 1)
                            let row = min(max(Int(point.y / geometry.size.height * Double(rows)), 0), rows - 1)
                            onSelect(min(row * columns + column, blocks.count - 1))
                        }
                }
            }
        }
        .frame(height: PhotoRecDesign.blockMapHeight)
        .accessibilityLabel("Block map: \(blocks.count { $0 != .waiting }) of \(blocks.count) blocks read, \(blocks.count { $0 == .hasFiles }) with files")
    }

    private func style(_ block: ScanMonitor.Block) -> AnyShapeStyle {
        switch block {
        case .waiting: AnyShapeStyle(.quaternary)
        case .scanned: AnyShapeStyle(Color.accentColor.opacity(0.35))
        case .hasFiles, .reading: AnyShapeStyle(Color.accentColor)
        }
    }
}
