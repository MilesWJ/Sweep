import Foundation
import AppKit

struct InstalledApp: Identifiable, Hashable {
    var id: URL { url }
    let url: URL
    let name: String
    let bundleID: String?
    let size: Int64
    let lastUsed: Date?
    /// Support files the app left in ~/Library.
    let leftovers: [ScanItem]

    var leftoversSize: Int64 { leftovers.reduce(0) { $0 + $1.size } }
    var totalSize: Int64 { size + leftoversSize }
}

enum AppScanner {
    private static let leftoverFolders = [
        "Application Support", "Caches", "Preferences", "Saved Application State",
        "Containers", "Group Containers", "HTTPStorages", "WebKit", "Logs",
        "LaunchAgents", "Cookies", "Application Scripts"
    ]

    /// Apps macOS itself protects, which can't be moved to the Trash.
    private static let protectedBundleIDs: Set<String> = ["com.apple.Safari"]

    /// Every app in /Applications and ~/Applications that can be removed, each with
    /// its leftovers. Only apps macOS protects (and Sweep itself) are left out.
    static func scan() -> [InstalledApp] {
        let folders = [URL(fileURLWithPath: "/Applications"), Paths.home.appendingPathComponent("Applications")]
        // List the Library folders once and match every app against them.
        let libraryItems = leftoverLibraryItems()

        var apps: [InstalledApp] = []
        for folder in folders {
            for url in FileSize.children(of: folder) where url.pathExtension == "app" {
                if let app = makeApp(at: url, libraryItems: libraryItems) { apps.append(app) }
            }
        }
        return apps.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// A single app, for one dragged in from Finder. Nil if it can't be removed.
    static func app(at url: URL) -> InstalledApp? {
        makeApp(at: url, libraryItems: leftoverLibraryItems())
    }

    private static func leftoverLibraryItems() -> [URL] {
        leftoverFolders.flatMap { FileSize.children(of: Paths.lib($0)) }
    }

    private static func makeApp(at url: URL, libraryItems: [URL]) -> InstalledApp? {
        guard url.pathExtension == "app" else { return nil }
        let resolved = url.resolvingSymlinksInPath().standardizedFileURL
        if resolved == Bundle.main.bundleURL.standardizedFileURL { return nil }
        if resolved.path.hasPrefix("/System/") { return nil }
        guard SafetyGuard.canRemove(url) else { return nil }

        let bundleID = Bundle(url: url)?.bundleIdentifier
        if let bundleID, protectedBundleIDs.contains(bundleID) { return nil }

        let name = url.deletingPathExtension().lastPathComponent
        return InstalledApp(
            url: url,
            name: name,
            bundleID: bundleID,
            size: FileSize.allocatedSize(of: url),
            lastUsed: Spotlight.lastUsedDate(url),
            leftovers: leftovers(in: libraryItems, name: name, bundleID: bundleID)
        )
    }

    /// Library items that belong to an app, matched by bundle ID or exact app name.
    private static func leftovers(in items: [URL], name: String, bundleID: String?) -> [ScanItem] {
        let name = name.lowercased()
        let bundleID = bundleID?.lowercased()

        var result: [ScanItem] = []
        for url in items {
            let fileName = url.lastPathComponent.lowercased()
            let stem = url.deletingPathExtension().lastPathComponent.lowercased()

            var matches = fileName == name || stem == name
            if let bundleID, bundleID.count >= 8 {
                matches = matches
                    || fileName == bundleID
                    || stem == bundleID
                    || fileName.hasPrefix(bundleID + ".")
                    || fileName.hasSuffix("." + bundleID)
            }
            if matches {
                result.append(ScanItem(url: url, size: FileSize.allocatedSize(of: url)))
            }
        }
        return result.sorted { $0.size > $1.size }
    }
}

@MainActor
final class UninstallerModel: ObservableObject {
    @Published var apps: [InstalledApp] = []
    @Published var selection: Set<URL> = []
    @Published var search = ""
    @Published var isWorking = false
    @Published var hasScanned = false
    @Published var message: String?

    var filtered: [InstalledApp] {
        guard !search.isEmpty else { return apps }
        return apps.filter { $0.name.localizedCaseInsensitiveContains(search) }
    }

    var selectedApps: [InstalledApp] { apps.filter { selection.contains($0.id) } }
    var selectedTotal: Int64 { selectedApps.reduce(0) { $0 + $1.totalSize } }

    func isSelected(_ app: InstalledApp) -> Bool { selection.contains(app.id) }

    func setSelected(_ app: InstalledApp, _ on: Bool) {
        if on { selection.insert(app.id) } else { selection.remove(app.id) }
    }

    /// Adds apps dragged in from Finder to the list and ticks them.
    func addDropped(_ urls: [URL]) async {
        let appURLs = urls.filter { $0.pathExtension == "app" }
        guard !appURLs.isEmpty else {
            message = "Drop an app from Finder to uninstall it."
            return
        }
        let found = await Task.detached(priority: .userInitiated) {
            appURLs.compactMap { AppScanner.app(at: $0) }
        }.value

        for app in found where !apps.contains(where: { $0.id == app.id }) {
            apps.append(app)
        }
        apps.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        for app in found { selection.insert(app.id) }

        var notes: [String] = []
        if !found.isEmpty { notes.append("Ticked \(Self.names(found)), ready to uninstall.") }
        let refused = appURLs.count - found.count
        if refused > 0 {
            notes.append("\(refused) app\(refused == 1 ? " is" : "s are") protected by macOS and can't be removed.")
        }
        message = notes.joined(separator: " ")
    }

    /// Drops scan results to free memory (called when the window closes).
    func reset() {
        apps = []
        selection = []
        search = ""
        hasScanned = false
        message = nil
    }

    func scan() async {
        guard !isWorking else { return }
        isWorking = true
        let result = await Task.detached(priority: .userInitiated) { AppScanner.scan() }.value
        apps = result
        selection = selection.filter { id in result.contains { $0.id == id } }
        hasScanned = true
        isWorking = false
    }

    /// Moves every ticked app and its leftovers to the Trash. Apps that are open are skipped.
    func uninstallSelected() async {
        guard !isWorking else { return }
        let chosen = selectedApps
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let skipped = chosen.filter { app in app.bundleID.map { running.contains($0) } ?? false }
        let toRemove = chosen.filter { app in !skipped.contains(app) }

        let urls = toRemove
            .flatMap { [$0.url] + $0.leftovers.map(\.url) }
            .filter(SafetyGuard.canRemove)

        var notes: [String] = []
        if !urls.isEmpty {
            isWorking = true
            // NSWorkspace.recycle behaves like Finder's Move to Trash: it asks for
            // your password when an app is owned by the system (e.g. App Store apps).
            let (_, error): ([URL: URL], Error?) = await withCheckedContinuation { continuation in
                NSWorkspace.shared.recycle(urls) { newURLs, error in
                    continuation.resume(returning: (newURLs, error))
                }
            }
            let removed = toRemove.filter { !FileManager.default.fileExists(atPath: $0.url.path) }
            if !removed.isEmpty {
                notes.append("Moved \(Self.names(removed)) to the Trash.")
            }
            if removed.count < toRemove.count {
                let failed = toRemove.filter { app in !removed.contains(app) }
                notes.append("Couldn't remove \(Self.names(failed))\(error.map { ": \($0.localizedDescription)" } ?? ".")")
            }
            apps.removeAll { app in removed.contains(app) }
            for app in removed { selection.remove(app.id) }
            isWorking = false
        }
        if !skipped.isEmpty {
            notes.append("Skipped \(Self.names(skipped)) because \(skipped.count == 1 ? "it's" : "they're") open. Quit and try again.")
        }
        message = notes.joined(separator: " ")
    }

    private static func names(_ apps: [InstalledApp]) -> String {
        ListFormatter.localizedString(byJoining: apps.map(\.name))
    }
}
