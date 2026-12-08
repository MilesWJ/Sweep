import Foundation

struct LargeFile: Identifiable, Hashable {
    var id: URL { url }
    let url: URL
    let size: Int64
    let lastUsed: Date?
    let kind: String

    var isOld: Bool {
        guard let lastUsed else { return false }
        return lastUsed < Date().addingTimeInterval(-365 * 24 * 3600)
    }
}

enum LargeFilesFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case big = "Over 1 GB"
    case old = "Not opened in a year"
    case downloads = "Downloads"

    var id: String { rawValue }
}

enum LargeFileScanner {
    /// Walks your home folder (skipping ~/Library, hidden files and the
    /// insides of app bundles and photo libraries) for files over `minimumSize`.
    static func scan(minimumSize: Int64 = 50_000_000) -> [LargeFile] {
        let keys: [URLResourceKey] = [
            .isRegularFileKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey,
            .contentModificationDateKey, .localizedTypeDescriptionKey
        ]
        let keySet = Set(keys)
        let skipped: Set<String> = [
            Paths.library.path,
            Paths.home.appendingPathComponent("Applications").path
        ]

        guard let enumerator = FileManager.default.enumerator(
            at: Paths.home,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles, .skipsPackageDescendants],
            errorHandler: { _, _ in true }
        ) else { return [] }

        var found: [LargeFile] = []
        while let url = enumerator.nextObject() as? URL {
            if skipped.contains(url.path) {
                enumerator.skipDescendants()
                continue
            }
            guard let v = try? url.resourceValues(forKeys: keySet), v.isRegularFile == true else { continue }
            let size = Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0)
            guard size >= minimumSize else { continue }
            found.append(LargeFile(
                url: url,
                size: size,
                lastUsed: Spotlight.lastUsedDate(url) ?? v.contentModificationDate,
                kind: v.localizedTypeDescription ?? url.pathExtension.uppercased()
            ))
        }
        return found.sorted { $0.size > $1.size }
    }
}

@MainActor
final class LargeFilesModel: ObservableObject {
    @Published var files: [LargeFile] = []
    @Published var selection: Set<URL> = []
    @Published var filter: LargeFilesFilter = .all
    @Published var isWorking = false
    @Published var hasScanned = false
    @Published var message: String?

    var visible: [LargeFile] {
        switch filter {
        case .all:
            return files
        case .big:
            return files.filter { $0.size >= 1_000_000_000 }
        case .old:
            return files.filter(\.isOld)
        case .downloads:
            let prefix = Paths.downloads.path + "/"
            return files.filter { $0.url.path.hasPrefix(prefix) }
        }
    }

    var selectedFiles: [LargeFile] { files.filter { selection.contains($0.url) } }
    var selectedTotal: Int64 { selectedFiles.reduce(0) { $0 + $1.size } }

    /// Drops scan results to free memory (called when the window closes).
    func reset() {
        files = []
        selection = []
        hasScanned = false
        message = nil
    }

    func scan() async {
        guard !isWorking else { return }
        isWorking = true
        let result = await Task.detached(priority: .userInitiated) { LargeFileScanner.scan() }.value
        files = result
        selection = []
        hasScanned = true
        isWorking = false
    }

    func trashSelected() async {
        guard !isWorking else { return }
        let items = selectedFiles.map { ScanItem(url: $0.url, size: $0.size) }
        isWorking = true
        let report = await Task.detached(priority: .userInitiated) { Trash.move(items) }.value
        message = report.summary
        files.removeAll { !FileManager.default.fileExists(atPath: $0.url.path) }
        selection = []
        isWorking = false
    }

    func isSelected(_ file: LargeFile) -> Bool {
        selection.contains(file.url)
    }

    func setSelected(_ file: LargeFile, _ on: Bool) {
        if on { selection.insert(file.url) } else { selection.remove(file.url) }
    }
}
