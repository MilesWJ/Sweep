import SwiftUI
import AppKit

struct UninstallerView: View {
    @EnvironmentObject private var model: UninstallerModel
    @State private var confirming = false
    @State private var dropTargeted = false

    private var selectionText: String {
        let n = model.selection.count
        guard n > 0 else { return "Nothing yet" }
        return "\(n) app\(n == 1 ? "" : "s") · \(FileSize.format(model.selectedTotal))"
    }

    private var actionLabel: String {
        let n = model.selection.count
        return n > 1 ? "Uninstall \(n) apps →" : "Uninstall →"
    }

    var body: some View {
        PageLayout {
            PageIntro(
                title: "Uninstaller",
                text: "Remove any app the complete way. Tick apps below, or drag one here from Finder, and Sweep moves it to the Trash together with its support files, caches and preferences."
            )
            LabeledValue(label: "Selected", value: selectionText)
                .padding(.top, 30)
            Button(actionLabel) { confirming = true }
                .buttonStyle(TextActionStyle())
                .disabled(model.isWorking || model.selection.isEmpty)
                .padding(.top, 10)
            if let message = model.message {
                Text(message)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            TextField("Search apps", text: $model.search)
                .textFieldStyle(.plain)
                .padding(.vertical, 6)
                .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
                .padding(.top, 30)
            HStack(spacing: 16) {
                Button("Rescan") { Task { await model.scan() } }
                    .disabled(model.isWorking)
                if !model.selection.isEmpty {
                    Button("Clear selection") { model.selection = [] }
                }
            }
            .buttonStyle(TextActionStyle(weight: .regular))
            .foregroundStyle(.secondary)
            .padding(.top, 10)
        } content: {
            SectionBlock("Apps") {
                if model.isWorking && !model.hasScanned {
                    Text("Finding your apps and their leftover files…").foregroundStyle(.secondary)
                } else if model.filtered.isEmpty {
                    Text(model.search.isEmpty ? "No removable apps found." : "No apps match your search.")
                        .foregroundStyle(.secondary)
                } else {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        AppColumns(
                            check: { Color.clear },
                            name: { Text("Name").padding(.leading, AppIcon.size + 10) },
                            leftovers: Text("Leftover files"),
                            opened: Text("Last opened"), size: Text("Size")
                        )
                        .foregroundStyle(.secondary)

                        ForEach(model.filtered) { app in
                            AppColumns(
                                check: {
                                    Toggle("", isOn: Binding(
                                        get: { model.isSelected(app) },
                                        set: { model.setSelected(app, $0) }
                                    ))
                                    .toggleStyle(.checkbox)
                                    .labelsHidden()
                                },
                                name: {
                                    HStack(spacing: 10) {
                                        AppIcon(url: app.url)
                                        Text(app.name).font(Theme.strong)
                                            .lineLimit(1).truncationMode(.middle)
                                    }
                                },
                                leftovers: Text(app.leftovers.isEmpty
                                    ? "None found"
                                    : "\(app.leftovers.count) item\(app.leftovers.count == 1 ? "" : "s") · \(FileSize.format(app.leftoversSize))")
                                    .foregroundColor(.secondary),
                                opened: Text(app.lastUsed == nil ? "Never" : DateText.ago(app.lastUsed))
                                    .foregroundColor(.secondary),
                                size: Text(FileSize.format(app.totalSize))
                            )
                            .contextMenu {
                                Button("Show in Finder") {
                                    NSWorkspace.shared.activateFileViewerSelecting([app.url])
                                }
                                if !app.leftovers.isEmpty {
                                    Button("Show Leftover Files in Finder") {
                                        NSWorkspace.shared.activateFileViewerSelecting(app.leftovers.map(\.url))
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        .contentShape(Rectangle())
        .dropDestination(for: URL.self) { urls, _ in
            Task { await model.addDropped(urls) }
            return true
        } isTargeted: { dropTargeted = $0 }
        .overlay {
            if dropTargeted {
                Rectangle()
                    .strokeBorder(Color.primary.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [6, 6]))
                    .padding(-24)
                    .allowsHitTesting(false)
            }
        }
        .task { if !model.hasScanned { await model.scan() } }
        .confirmationDialog(
            "Uninstall \(model.selection.count) app\(model.selection.count == 1 ? "" : "s")?",
            isPresented: $confirming
        ) {
            Button("Move to Trash", role: .destructive) { Task { await model.uninstallSelected() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(ListFormatter.localizedString(byJoining: model.selectedApps.map(\.name))) and their leftover files (\(FileSize.format(model.selectedTotal)) in total) will go to the Trash. You can put them back until you empty it.")
        }
    }
}

/// One line of the borderless app table.
private struct AppColumns<Check: View, Name: View>: View {
    @ViewBuilder let check: () -> Check
    @ViewBuilder let name: () -> Name
    let leftovers: Text
    let opened: Text
    let size: Text

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 24) {
            check().frame(width: 20, alignment: .leading)
            name()
                .frame(maxWidth: .infinity, alignment: .leading)
                .layoutPriority(1)
            leftovers.lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            opened.lineLimit(1).frame(width: 140, alignment: .leading)
            size.frame(width: 90, alignment: .trailing)
        }
    }
}

/// The app's own icon, as Finder shows it.
private struct AppIcon: View {
    static let size: CGFloat = 20
    let url: URL

    var body: some View {
        Image(nsImage: AppIconCache.icon(for: url))
            .resizable()
            .interpolation(.high)
            .frame(width: Self.size, height: Self.size)
            .alignmentGuide(.firstTextBaseline) { d in d[VerticalAlignment.center] + 5 }
            .accessibilityHidden(true)
    }
}

/// Caches icons so scrolling the list doesn't ask Finder again for each row.
@MainActor
enum AppIconCache {
    private static var cache: [URL: NSImage] = [:]

    static func clear() { cache = [:] }

    static func icon(for url: URL) -> NSImage {
        if let image = cache[url] { return image }
        let image = NSWorkspace.shared.icon(forFile: url.path)
        image.size = NSSize(width: 64, height: 64)
        cache[url] = image
        return image
    }
}
