import Foundation
import Observation

/// The files of the current scan, and which of them are shown.
@MainActor
@Observable
final class RecoveredList {
    enum Filter: Hashable {
        case all
        case category(RecoveryCategory)
        case fileType(String)
    }

    private(set) var files: [RecoveredFile] = []
    private(set) var visible: [RecoveredFile] = []
    private(set) var types: [(type: String, count: Int)] = []
    private(set) var statistics = RecoveryCategory.allCases.map { FileStatRow(category: $0, count: 0) }
    private(set) var totalBytes: Int64 = 0
    var selection: URL?
    var filter: Filter = .all {
        didSet { updateVisibleFiles() }
    }
    /// The clicked column header; empty keeps the order the files were found in.
    var sortOrder: [KeyPathComparator<RecoveredFile>] = [] {
        didSet { updateVisibleFiles() }
    }

    var selected: RecoveredFile? {
        guard let selection else { return nil }
        return visible.first { $0.url == selection }
    }

    func replace(with new: [RecoveredFile]) {
        guard new != files else { return }
        files = new
        var counts: [String: Int] = [:]
        var bytes: Int64 = 0
        for file in new {
            counts[file.type, default: 0] += 1
            bytes += file.size
        }
        totalBytes = bytes
        types = counts.map { (type: $0.key, count: $0.value) }.sorted { $0.type < $1.type }
        var categories: [RecoveryCategory: Int] = [:]
        for (ext, count) in counts {
            categories[.matching(ext), default: 0] += count
        }
        let rows = RecoveryCategory.allCases.map { FileStatRow(category: $0, count: categories[$0, default: 0]) }
        if statistics != rows { statistics = rows }

        switch filter {
        case .category(let category) where categories[category] == nil:
            filter = .all
        case .fileType(let ext) where counts[ext] == nil:
            filter = .all
        default:
            updateVisibleFiles()
        }
    }

    func clear() {
        replace(with: [])
        filter = .all
        selection = nil
    }

    private func updateVisibleFiles() {
        switch filter {
        case .all: visible = files
        case .category(let category): visible = files.filter { RecoveryCategory.matching($0.type) == category }
        case .fileType(let ext): visible = files.filter { $0.type == ext }
        }
        if !sortOrder.isEmpty {
            visible.sort(using: sortOrder)
        }
        if let selection, !visible.contains(where: { $0.url == selection }) {
            self.selection = nil
        }
    }
}
