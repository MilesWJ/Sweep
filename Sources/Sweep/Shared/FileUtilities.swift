import Foundation
import AppKit
import CoreServices

/// One file or folder found by a scan, with its size on disk.
struct ScanItem: Identifiable, Hashable {
    var id: URL { url }
    let url: URL
    let size: Int64
}

enum Paths {
    static let home = FileManager.default.homeDirectoryForCurrentUser
    static var library: URL { home.appendingPathComponent("Library") }
    static func lib(_ sub: String) -> URL { library.appendingPathComponent(sub) }
    static var downloads: URL { home.appendingPathComponent("Downloads") }
}

enum FileSize {
    static let keys: [URLResourceKey] = [
        .isDirectoryKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey
    ]
    private static let keySet = Set(keys)

    static func format(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    static func formatMemory(_ bytes: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .memory)
    }

    /// Size on disk of a file, or of everything inside a folder. Symlinks count as zero.
    static func allocatedSize(of url: URL) -> Int64 {
        guard let values = try? url.resourceValues(forKeys: keySet) else { return 0 }
        if values.isSymbolicLink == true { return 0 }
        if values.isDirectory != true {
            return Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0)
        }
        guard let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: keys,
            options: [],
            errorHandler: { _, _ in true }
        ) else { return 0 }

        var total: Int64 = 0
        for case let file as URL in enumerator {
            guard let v = try? file.resourceValues(forKeys: keySet),
                  v.isDirectory != true, v.isSymbolicLink != true else { continue }
            total += Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0)
        }
        return total
    }

    /// The direct children of a folder (empty if it doesn't exist or can't be read).
    static func children(of url: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(
            at: url, includingPropertiesForKeys: keys, options: []
        )) ?? []
    }
}

/// Refuses anything outside your home folder or /Applications, and never
/// touches the top-level folders themselves.
enum SafetyGuard {
    private static let protectedPaths: Set<String> = {
        let home = Paths.home.standardizedFileURL.path
        let top = ["", "/Library", "/Library/Caches", "/Library/Logs", "/Library/Application Support",
                   "/Library/Preferences", "/Library/Containers", "/Library/Group Containers",
                   "/Documents", "/Desktop", "/Downloads", "/Movies", "/Music", "/Pictures",
                   "/Applications", "/Public", "/.Trash"]
        return Set(top.map { home + $0 } + ["/Applications", "/"])
    }()

    static func canRemove(_ url: URL) -> Bool {
        let path = url.standardizedFileURL.path
        if protectedPaths.contains(path) { return false }
        let home = Paths.home.standardizedFileURL.path
        return path.hasPrefix(home + "/") || path.hasPrefix("/Applications/")
    }
}

struct TrashReport {
    var moved = 0
    var bytes: Int64 = 0
    var failed: [String] = []

    var summary: String {
        var text = "Moved \(moved) item\(moved == 1 ? "" : "s") to the Trash. "
        text += "Empty the Trash to free \(FileSize.format(bytes))."
        if !failed.isEmpty {
            text += " \(failed.count) item\(failed.count == 1 ? " was" : "s were") skipped because it's in use or protected."
        }
        return text
    }
}

enum Trash {
    /// Moves items to the Trash (never deletes them outright).
    static func move(_ items: [ScanItem]) -> TrashReport {
        var report = TrashReport()
        for item in items {
            guard SafetyGuard.canRemove(item.url) else {
                report.failed.append(item.url.path)
                continue
            }
            do {
                try FileManager.default.trashItem(at: item.url, resultingItemURL: nil)
                report.moved += 1
                report.bytes += item.size
            } catch {
                report.failed.append(item.url.path)
            }
        }
        return report
    }
}

enum Spotlight {
    /// When the file or app was last opened, according to Spotlight.
    static func lastUsedDate(_ url: URL) -> Date? {
        guard let item = MDItemCreateWithURL(kCFAllocatorDefault, url as CFURL) else { return nil }
        return MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date
    }
}

enum DateText {
    private static let relative: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .full
        return f
    }()

    static func ago(_ date: Date?) -> String {
        guard let date else { return "Unknown" }
        return relative.localizedString(for: date, relativeTo: Date())
    }
}
