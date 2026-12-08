import SwiftUI

enum SidebarSection: String, CaseIterable, Identifiable, Hashable {
    case dashboard, junk, large, uninstaller, monitor

    var id: String { rawValue }

    /// Short name used in the top navigation.
    var title: String {
        switch self {
        case .dashboard: return "Overview"
        case .junk: return "Junk"
        case .large: return "Files"
        case .uninstaller: return "Uninstaller"
        case .monitor: return "Monitor"
        }
    }
}

struct ContentView: View {
    @EnvironmentObject private var router: AppRouter

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header

                    Group {
                        switch router.section {
                        case .dashboard: DashboardView(section: $router.section)
                        case .junk: JunkView()
                        case .large: LargeFilesView()
                        case .uninstaller: UninstallerView()
                        case .monitor: MonitorView()
                        }
                    }
                    .padding(.top, 96)

                    // Pushes the credit to the bottom of the window on short pages.
                    Spacer(minLength: 80)
                    Text("Created by Miles James with love <3").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: max(geo.size.height - 96, 0), alignment: .topLeading)
                .padding(.horizontal, 56)
                .padding(.vertical, 48)
            }
        }
        .font(Theme.body)
        .lineSpacing(5)
        .background(Theme.background)
    }

    private var header: some View {
        HStack(alignment: .lastTextBaseline) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Sweep").font(Theme.strong)
                Text("Mac cleaner").foregroundStyle(.secondary)
            }
            Spacer(minLength: 24)
            HStack(spacing: 24) {
                ForEach(Array(SidebarSection.allCases.enumerated()), id: \.element) { index, item in
                    Button(item.title) { router.section = item }
                        .buttonStyle(TextActionStyle(weight: item == router.section ? .medium : .regular))
                        .foregroundStyle(item == router.section ? Color.primary : Color.secondary)
                        .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
                        .accessibilityAddTraits(item == router.section ? .isSelected : [])
                }
            }
        }
    }
}
