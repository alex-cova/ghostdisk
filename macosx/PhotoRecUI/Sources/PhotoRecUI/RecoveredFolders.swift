import Foundation

/// Reads the recup_dir folders a scan writes into the destination.
actor RecoveredFolders {
    private let destination: URL
    private let olderFolders: Set<String>
    private var cache: [String: [RecoveredFile]] = [:]

    /// Folders already there belong to earlier scans and are left out.
    init(destination: URL) {
        self.destination = destination
        olderFolders = Set(Self.folderNames(in: destination))
    }

    /// Only the two newest folders change while scanning; `everything` rereads them all.
    func files(everything: Bool) -> [RecoveredFile] {
        let names = Self.folderNames(in: destination)
            .filter { !olderFolders.contains($0) }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        for (index, name) in names.enumerated() where everything || cache[name] == nil || index >= names.count - 2 {
            cache[name] = Self.list(destination.appending(path: name))
        }
        return names.flatMap { cache[$0] ?? [] }
    }

    /// Moves this scan's files into "Recovered <date>/<type>/" and removes the emptied
    /// recup_dir folders. A file that cannot be moved stays where it is.
    func groupByType(date: Date) -> (folder: URL, files: [RecoveredFile])? {
        let recovered = files(everything: true)
        guard !recovered.isEmpty else { return nil }
        let manager = FileManager.default
        let stamp = date.formatted(Date.VerbatimFormatStyle(
            format: "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)).\(minute: .twoDigits)",
            locale: Locale(identifier: "en_US_POSIX"), timeZone: .current, calendar: Calendar(identifier: .gregorian)))
        var target = destination.appending(path: "Recovered \(stamp)")
        var number = 2
        while manager.fileExists(atPath: target.path) {
            target = destination.appending(path: "Recovered \(stamp) (\(number))")
            number += 1
        }
        let moved = recovered.map { file in
            let folder = target.appending(path: file.type.isEmpty ? "other" : file.type)
            let url = folder.appending(path: file.name)
            do {
                try manager.createDirectory(at: folder, withIntermediateDirectories: true)
                try manager.moveItem(at: file.url, to: url)
            } catch {
                return file
            }
            return RecoveredFile(url: url, size: file.size)
        }
        for name in cache.keys {
            removeIfEmptied(destination.appending(path: name), keepingReportIn: target)
        }
        cache = [:]
        return (target, moved)
    }

    private func removeIfEmptied(_ folder: URL, keepingReportIn target: URL) {
        let manager = FileManager.default
        guard let left = try? manager.contentsOfDirectory(atPath: folder.path),
              left.allSatisfy({ $0 == "report.xml" }) else { return }
        if !left.isEmpty {
            let report = target.appending(path: "report \(folder.pathExtension).xml")
            guard (try? manager.moveItem(at: folder.appending(path: "report.xml"), to: report)) != nil else { return }
        }
        // rmdir only removes an empty folder.
        rmdir(folder.path)
    }

    private static func folderNames(in url: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? [])
            .filter { $0.hasPrefix("recup_dir.") }
    }

    private static func list(_ folder: URL) -> [RecoveredFile] {
        let items = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey])) ?? []
        return items
            .compactMap { url -> RecoveredFile? in
                guard url.lastPathComponent != "report.xml",
                      let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
                      values.isRegularFile == true else { return nil }
                return RecoveredFile(url: url, size: Int64(values.fileSize ?? 0))
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}
