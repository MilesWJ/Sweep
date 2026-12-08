import SwiftUI

struct MonitorView: View {
    @EnvironmentObject private var monitor: SystemMonitor
    @AppStorage(AppDelegate.showCPUKey) private var showCPUInMenuBar = true

    var body: some View {
        PageLayout {
            PageIntro(title: "System Monitor", text: "What your Mac is doing right now. Updates every second.")
            Toggle("Show CPU next to the menu bar icon", isOn: $showCPUInMenuBar)
                .toggleStyle(.checkbox)
                .padding(.top, 10)
        } content: {
            SectionBlock("Now") {
                LazyVGrid(columns: spreadColumns(minimum: 220), alignment: .leading, spacing: 30) {
                    Meter(label: "CPU", value: "\(Int(monitor.cpuPercent.rounded()))%",
                          detail: "\(monitor.coreCount) cores", history: monitor.cpuHistory)
                    Meter(label: "Memory", value: FileSize.formatMemory(monitor.memoryUsed),
                          detail: "of \(FileSize.formatMemory(monitor.memoryTotal))", history: monitor.memoryHistory)
                    Meter(label: "Disk", value: "\(FileSize.format(monitor.diskFree)) free",
                          detail: "of \(FileSize.format(monitor.diskTotal))", history: monitor.diskHistory)
                }
            }

            SectionBlock("Busiest processes") {
                VStack(alignment: .leading, spacing: 14) {
                    ProcessColumns(name: Text("Process"), cpu: Text("CPU"), memory: Text("Memory")) { Color.clear }
                        .foregroundStyle(.secondary)
                    ForEach(monitor.processes) { row in
                        ProcessColumns(
                            name: Text(row.name).font(Theme.strong),
                            cpu: Text(String(format: "%.1f%%", row.cpu)),
                            memory: Text(FileSize.formatMemory(row.memory)).foregroundColor(.secondary)
                        ) {
                            if row.canQuit {
                                Button("Quit") { monitor.quit(row) }.buttonStyle(TextActionStyle())
                            }
                        }
                    }
                }
            }
        }
        .onAppear { monitor.showsProcesses = true }
        .onDisappear { monitor.showsProcesses = false }
    }
}

private struct ProcessColumns<Action: View>: View {
    let name: Text
    let cpu: Text
    let memory: Text
    @ViewBuilder let action: () -> Action

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 24) {
            name.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            cpu.frame(width: 120, alignment: .trailing)
            memory.frame(width: 120, alignment: .trailing)
            action().frame(width: 80, alignment: .trailing)
        }
    }
}

private struct Meter: View {
    let label: String
    let value: String
    let detail: String
    let history: [Double]

    /// Always 30 bars; empty slots on the left until the history fills up.
    private var bars: [Double] {
        Array(repeating: 0, count: max(0, monitorHistoryLength - history.count)) + history.suffix(monitorHistoryLength)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label).foregroundStyle(.secondary)
            Text(value).font(Theme.strong)
            Text(detail).foregroundStyle(.secondary)
            // 30 plain bars; lighter than pulling in the Charts framework.
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(Array(bars.enumerated()), id: \.offset) { _, value in
                    Rectangle()
                        .fill(Color.primary.opacity(0.18))
                        .frame(height: max(1, 48 * CGFloat(min(value, 100)) / 100))
                }
            }
            .frame(height: 48, alignment: .bottom)
            .padding(.top, 14)
            .accessibilityHidden(true)
        }
    }
}
