import Foundation

struct JunkCategory: Identifiable {
    let id: String
    let name: String
    let location: String
    let items: [ScanItem]
    var isSelected = true

    var total: Int64 { items.reduce(0) { $0 + $1.size } }
}

enum JunkScanner {
    static func scan() -> [JunkCategory] {
        let ownID = Bundle.main.bundleIdentifier ?? "com.mileswjames.sweep"

        // App caches. Apple's own caches are left alone because macOS manages them.
        let caches = FileSize.children(of: Paths.lib("Caches")).filter { url in
            let name = url.lastPathComponent
            return !name.hasPrefix("com.apple.") && !name.hasPrefix(".")
                && name != ownID && name != "CloudKit"
        }

        let logs = FileSize.children(of: Paths.lib("Logs"))

        // Build caches developers pile up: Xcode, npm and Gradle.
        let devFolders = [
            Paths.lib("Developer/Xcode/DerivedData"),
            Paths.home.appendingPathComponent(".npm/_cacache"),
            Paths.home.appendingPathComponent(".gradle/caches")
        ]
        let dev = devFolders.flatMap { FileSize.children(of: $0) }

        let installerTypes: Set<String> = ["dmg", "pkg", "mpkg", "xip"]
        let installers = FileSize.children(of: Paths.downloads).filter {
            installerTypes.contains($0.pathExtension.lowercased())
        }

        return [
            make("caches", "User caches", "~/Library/Caches", caches),
            make("logs", "Logs", "~/Library/Logs", logs),
            make("dev", "Developer caches", "Xcode DerivedData, npm and Gradle caches", dev),
            make("installers", "Old installers", "~/Downloads (.dmg, .pkg, .xip)", installers)
        ].filter { !$0.items.isEmpty }
    }

    private static func make(_ id: String, _ name: String, _ location: String, _ urls: [URL]) -> JunkCategory {
        let items = urls
            .map { ScanItem(url: $0, size: FileSize.allocatedSize(of: $0)) }
            .filter { $0.size > 0 }
            .sorted { $0.size > $1.size }
        return JunkCategory(id: id, name: name, location: location, items: items)
    }
}

@MainActor
final class JunkModel: ObservableObject {
    @Published var categories: [JunkCategory] = []
    @Published var isWorking = false
    @Published var hasScanned = false
    @Published var lastScan: Date?
    @Published var message: String?

    var selectedItems: [ScanItem] { categories.filter(\.isSelected).flatMap(\.items) }
    var selectedTotal: Int64 { categories.filter(\.isSelected).reduce(0) { $0 + $1.total } }

    /// Drops scan results to free memory (called when the window closes).
    func reset() {
        categories = []
        hasScanned = false
        message = nil
    }

    func scan() async {
        guard !isWorking else { return }
        isWorking = true
        let result = await Task.detached(priority: .userInitiated) { JunkScanner.scan() }.value
        categories = result
        hasScanned = true
        lastScan = Date()
        isWorking = false
    }

    func clean() async {
        guard !isWorking else { return }
        let items = selectedItems
        isWorking = true
        let report = await Task.detached(priority: .userInitiated) { Trash.move(items) }.value
        message = report.summary
        isWorking = false
        await scan()
    }
}
