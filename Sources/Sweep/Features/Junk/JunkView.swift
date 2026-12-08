import SwiftUI
import AppKit

struct JunkView: View {
    @EnvironmentObject private var model: JunkModel
    @State private var confirming = false

    /// The biggest single items across the selected categories.
    private var largestItems: [ScanItem] {
        Array(model.selectedItems.sorted { $0.size > $1.size }.prefix(12))
    }

    var body: some View {
        PageLayout {
            PageIntro(
                title: "System Junk",
                text: "Files apps and tools leave behind in your Library and Downloads. Apps rebuild their caches as you use them, so the first launch after cleaning may be a little slower."
            )
            if model.hasScanned {
                LabeledValue(label: "Selected", value: FileSize.format(model.selectedTotal))
                    .padding(.top, 30)
                Button("Move to Trash →") { confirming = true }
                    .buttonStyle(TextActionStyle())
                    .disabled(model.isWorking || model.selectedTotal == 0)
                    .padding(.top, 10)
            }
            Group {
                if model.isWorking {
                    ScanningText()
                } else {
                    Text(model.message ?? "You can put anything back from the Trash until you empty it.")
                }
            }
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, model.hasScanned ? 0 : 10)
        } content: {
            if model.hasScanned {
                SectionBlock("Found") {
                    if model.categories.isEmpty {
                        Text("Nothing to clean. Your Library is already tidy.").foregroundStyle(.secondary)
                    } else {
                        LazyVGrid(columns: spreadColumns(minimum: 300), alignment: .leading, spacing: 30) {
                            ForEach($model.categories) { $category in
                                CategoryCheck(category: $category)
                            }
                        }
                    }
                }

                if !largestItems.isEmpty {
                    SectionBlock("Largest items") {
                        LazyVGrid(columns: spreadColumns(minimum: 300), alignment: .leading, spacing: 6) {
                            ForEach(largestItems) { item in
                                HStack {
                                    Text(item.url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                                    Spacer(minLength: 16)
                                    Text(FileSize.format(item.size))
                                }
                                .foregroundStyle(.secondary)
                                .contextMenu {
                                    Button("Show in Finder") {
                                        NSWorkspace.shared.activateFileViewerSelecting([item.url])
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        .task { if !model.hasScanned { await model.scan() } }
        .confirmationDialog(
            "Move \(FileSize.format(model.selectedTotal)) of junk to the Trash?",
            isPresented: $confirming
        ) {
            Button("Move to Trash") { Task { await model.clean() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You can put anything back from the Trash until you empty it.")
        }
    }
}

private struct CategoryCheck: View {
    @Binding var category: JunkCategory

    var body: some View {
        Toggle(isOn: $category.isSelected) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(category.name).font(Theme.strong)
                    Spacer(minLength: 16)
                    Text(FileSize.format(category.total)).foregroundStyle(.secondary)
                }
                Text("\(category.location) · \(category.items.count) item\(category.items.count == 1 ? "" : "s")")
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .toggleStyle(.checkbox)
    }
}
