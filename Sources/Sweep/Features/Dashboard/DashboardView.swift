import SwiftUI

struct DashboardView: View {
    @Binding var section: SidebarSection

    @EnvironmentObject var junk: JunkModel
    @EnvironmentObject var large: LargeFilesModel
    @EnvironmentObject var apps: UninstallerModel
    @EnvironmentObject var monitor: SystemMonitor

    private var isScanning: Bool { junk.isWorking || large.isWorking || apps.isWorking }
    private var usedBytes: Int64 { max(monitor.diskTotal - monitor.diskFree, 0) }

    private var lastScanText: String {
        guard let date = junk.lastScan else { return "Last scan: never" }
        return "Last scan: " + DateText.ago(date)
    }

    var body: some View {
        PageLayout {
            PageIntro(
                title: "Your Mac at a glance",
                text: "Sweep finds caches, forgotten files and apps you no longer use. Everything it removes goes to the Trash first, so you can put anything back until you empty it."
            )
            Button("\(junk.hasScanned ? "Scan again" : "Run Smart Scan") →") {
                Task { await junk.scan() }
                Task { await large.scan() }
                Task { await apps.scan() }
            }
            .buttonStyle(TextActionStyle())
            .disabled(isScanning)
            .padding(.top, 10)
            Group {
                if isScanning { ScanningText() } else { Text(lastScanText) }
            }
            .foregroundStyle(.secondary)
        } content: {
            SectionBlock("Storage") {
                LazyVGrid(columns: spreadColumns(minimum: 180), alignment: .leading, spacing: 22) {
                    LabeledValue(label: "Startup disk", value: "Macintosh HD")
                    LabeledValue(label: "Free", value: FileSize.format(monitor.diskFree))
                    LabeledValue(label: "Used", value: "\(FileSize.format(usedBytes)) of \(FileSize.format(monitor.diskTotal))")
                    LabeledValue(label: "Can be cleaned",
                                 value: junk.hasScanned ? FileSize.format(junk.selectedTotal) : "Run a scan")
                }
                HairlineBar(fraction: monitor.diskUsedPercent / 100)
            }

            SectionBlock("Clean up") {
                LazyVGrid(columns: spreadColumns(minimum: 200), alignment: .leading, spacing: 30) {
                    ToolLink(value: junk.hasScanned ? FileSize.format(junk.selectedTotal) : "—",
                             title: "System Junk", detail: "Caches, logs and old installers.") { section = .junk }
                    ToolLink(value: large.hasScanned ? "\(large.files.count) files" : "—",
                             title: "Large & Old Files", detail: "Over 50 MB, or not opened in a year.") { section = .large }
                    ToolLink(value: apps.hasScanned ? "\(apps.apps.count) apps" : "—",
                             title: "Uninstaller", detail: "Remove any app along with the files it leaves behind.") { section = .uninstaller }
                    ToolLink(value: "CPU \(Int(monitor.cpuPercent.rounded()))%",
                             title: "System Monitor",
                             detail: "Memory \(FileSize.formatMemory(monitor.memoryUsed)) of \(FileSize.formatMemory(monitor.memoryTotal)) in use.") { section = .monitor }
                }
            }
        }
    }
}

private struct ToolLink: View {
    let value: String
    let title: String
    let detail: String
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).foregroundStyle(.secondary)
            LinkBlock(title: title, detail: detail, action: action)
        }
    }
}
