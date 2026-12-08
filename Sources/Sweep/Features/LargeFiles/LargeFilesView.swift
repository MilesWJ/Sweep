import SwiftUI
import AppKit

struct LargeFilesView: View {
    @EnvironmentObject private var model: LargeFilesModel
    @State private var confirming = false

    private var selectionText: String {
        let n = model.selection.count
        return n == 0 ? "Nothing selected" : "\(n) selected · \(FileSize.format(model.selectedTotal))"
    }

    var body: some View {
        PageLayout {
            PageIntro(
                title: "Large & Old Files",
                text: "Files over 50 MB in your home folder. Your Library, hidden files and the inside of app and photo libraries are left out."
            )
            VStack(alignment: .leading, spacing: 4) {
                ForEach(LargeFilesFilter.allCases) { filter in
                    Button(filter.rawValue) { model.filter = filter }
                        .buttonStyle(TextActionStyle(weight: model.filter == filter ? .medium : .regular))
                        .foregroundStyle(model.filter == filter ? Color.primary : Color.secondary)
                }
            }
            .padding(.top, 20)

            Text(selectionText).foregroundStyle(.secondary).padding(.top, 20)
            Button("Move to Trash →") { confirming = true }
                .buttonStyle(TextActionStyle())
                .disabled(model.isWorking || model.selection.isEmpty)
            HStack(spacing: 16) {
                Button("Rescan") { Task { await model.scan() } }
                    .buttonStyle(TextActionStyle(weight: .regular))
                    .foregroundStyle(.secondary)
                    .disabled(model.isWorking)
            }
            .padding(.top, 10)
            if let message = model.message {
                Text(message).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).padding(.top, 10)
            }
        } content: {
            SectionBlock("Files") {
                if model.isWorking && !model.hasScanned {
                    Text("Looking through your files. This can take a minute…").foregroundStyle(.secondary)
                } else if model.visible.isEmpty {
                    Text("No files match this filter.").foregroundStyle(.secondary)
                } else {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        FileColumns(
                            check: { Color.clear },
                            name: Text("Name"), folder: Text("Folder"), kind: Text("Kind"),
                            opened: Text("Last opened"), size: Text("Size")
                        )
                        .foregroundStyle(.secondary)

                        ForEach(model.visible) { file in
                            FileColumns(
                                check: {
                                    Toggle("", isOn: Binding(
                                        get: { model.isSelected(file) },
                                        set: { model.setSelected(file, $0) }
                                    ))
                                    .toggleStyle(.checkbox)
                                    .labelsHidden()
                                },
                                name: Text(file.url.lastPathComponent).font(Theme.strong),
                                folder: Text(file.url.deletingLastPathComponent().path
                                    .replacingOccurrences(of: Paths.home.path, with: "~")).foregroundColor(.secondary),
                                kind: Text(file.kind).foregroundColor(.secondary),
                                opened: Text(DateText.ago(file.lastUsed)).foregroundColor(.secondary),
                                size: Text(FileSize.format(file.size))
                            )
                            .contextMenu {
                                Button("Show in Finder") {
                                    NSWorkspace.shared.activateFileViewerSelecting([file.url])
                                }
                            }
                        }
                    }
                }
            }
        }
        .task { if !model.hasScanned { await model.scan() } }
        .confirmationDialog(
            "Move \(model.selection.count) file\(model.selection.count == 1 ? "" : "s") (\(FileSize.format(model.selectedTotal))) to the Trash?",
            isPresented: $confirming
        ) {
            Button("Move to Trash") { Task { await model.trashSelected() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Make sure you have a backup of anything you still need. You can restore files from the Trash until you empty it.")
        }
    }
}

/// One line of the borderless file table: name and folder share the spare width.
private struct FileColumns<Check: View>: View {
    @ViewBuilder let check: () -> Check
    let name: Text
    let folder: Text
    let kind: Text
    let opened: Text
    let size: Text

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 24) {
            check().frame(width: 20, alignment: .leading)
            name.lineLimit(1).truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
                .layoutPriority(1)
            folder.lineLimit(1).truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
            kind.lineLimit(1).frame(width: 110, alignment: .leading)
            opened.lineLimit(1).frame(width: 140, alignment: .leading)
            size.frame(width: 80, alignment: .trailing)
        }
    }
}
