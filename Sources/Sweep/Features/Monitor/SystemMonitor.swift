import Foundation
import AppKit
import Darwin

struct ProcessRow: Identifiable {
    let id: Int32          // process ID
    let name: String
    let cpu: Double        // percent of one core
    let memory: UInt64     // resident memory in bytes
    var canQuit = false
}

private struct CPUTicks {
    let busy: UInt64
    let total: UInt64
}

enum SystemStats {
    fileprivate static func cpuTicks() -> CPUTicks? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(
            MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride
        )
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        // cpu_ticks order: user, system, idle, nice
        let user = UInt64(info.cpu_ticks.0)
        let system = UInt64(info.cpu_ticks.1)
        let idle = UInt64(info.cpu_ticks.2)
        let nice = UInt64(info.cpu_ticks.3)
        return CPUTicks(busy: user + system + nice, total: user + system + idle + nice)
    }

    /// Roughly what Activity Monitor calls "Memory Used": app memory + wired + compressed.
    static func memoryUsed() -> UInt64 {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride
        )
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }

        var pageSize: vm_size_t = 0
        host_page_size(mach_host_self(), &pageSize)

        let internalPages = UInt64(stats.internal_page_count)
        let purgeable = UInt64(stats.purgeable_count)
        let appPages = internalPages > purgeable ? internalPages - purgeable : 0
        let pages = appPages + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)
        return pages * UInt64(pageSize)
    }

    static func disk() -> (free: Int64, total: Int64) {
        let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
        guard let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: keys) else { return (0, 0) }
        return (v.volumeAvailableCapacityForImportantUsage ?? 0, Int64(v.volumeTotalCapacity ?? 0))
    }

    /// The busiest processes, read from `ps` (no special permissions needed).
    static func topProcesses(limit: Int = 8) -> [ProcessRow] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/ps")
        process.arguments = ["-Aceo", "pid=,pcpu=,rss=,comm=", "-r"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        var rows: [ProcessRow] = []
        for line in String(decoding: data, as: UTF8.self).split(separator: "\n") {
            let parts = line.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
            guard parts.count == 4,
                  let pid = Int32(parts[0]),
                  let cpu = Double(parts[1].replacingOccurrences(of: ",", with: ".")),
                  let rssKB = UInt64(parts[2]) else { continue }
            rows.append(ProcessRow(id: pid, name: String(parts[3]), cpu: cpu, memory: rssKB * 1024))
            if rows.count == limit { break }
        }
        return rows
    }
}

/// How many one-second samples the charts keep.
let monitorHistoryLength = 30

/// Samples CPU, memory and disk only as much as what's on screen needs:
/// - window closed, CPU shown in the menu bar: CPU only, every 2 seconds
/// - window closed, CPU hidden: nothing at all (the timer stops)
/// - window open: CPU and memory every second, disk every 10 seconds
/// - Monitor page open: also the busiest processes, every 3 seconds
@MainActor
final class SystemMonitor: ObservableObject {
    @Published var cpuPercent: Double = 0
    @Published var memoryUsed: UInt64 = 0
    @Published var diskFree: Int64 = 0
    @Published var diskTotal: Int64 = 0
    @Published var cpuHistory: [Double] = []
    @Published var memoryHistory: [Double] = []
    @Published var diskHistory: [Double] = []
    @Published var processes: [ProcessRow] = []

    let memoryTotal = ProcessInfo.processInfo.physicalMemory
    let coreCount = ProcessInfo.processInfo.activeProcessorCount

    var memoryPercent: Double {
        memoryTotal == 0 ? 0 : Double(memoryUsed) / Double(memoryTotal) * 100
    }
    var diskUsedPercent: Double {
        diskTotal == 0 ? 0 : Double(diskTotal - diskFree) / Double(diskTotal) * 100
    }

    /// Set by the app when the main window opens or closes.
    var windowOpen = false { didSet { if windowOpen != oldValue { windowChanged() } } }
    /// Set while the Monitor page is on screen.
    var showsProcesses = false { didSet { if showsProcesses { tickCount = 0 } else { processes = [] } } }
    /// Mirrors the "Show CPU next to the menu bar icon" setting.
    var menuBarCPU = true { didSet { if menuBarCPU != oldValue { reschedule() } } }

    private var timer: Timer?
    private var interval: TimeInterval = 0
    private var lastTicks: CPUTicks?
    private var tickCount = 0

    private func windowChanged() {
        if windowOpen {
            tickCount = 0
            sample()
        } else {
            // Free what only the window needed.
            cpuHistory = []
            memoryHistory = []
            diskHistory = []
            processes = []
        }
        reschedule()
    }

    private func reschedule() {
        let wanted: TimeInterval = windowOpen ? 1 : (menuBarCPU ? 2 : 0)
        guard wanted != interval else { return }
        timer?.invalidate()
        timer = nil
        interval = wanted
        guard wanted > 0 else {
            lastTicks = nil
            return
        }
        let timer = Timer(timeInterval: wanted, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.sample() }
        }
        timer.tolerance = wanted * 0.25   // lets macOS batch wake-ups to save energy
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func sample() {
        if let ticks = SystemStats.cpuTicks() {
            if let last = lastTicks, ticks.total > last.total {
                cpuPercent = Double(ticks.busy - last.busy) / Double(ticks.total - last.total) * 100
            }
            lastTicks = ticks
        }
        defer { tickCount += 1 }
        guard windowOpen else { return }

        memoryUsed = SystemStats.memoryUsed()
        if tickCount % 10 == 0 {
            let disk = SystemStats.disk()
            diskFree = disk.free
            diskTotal = disk.total
        }
        if showsProcesses && tickCount % 3 == 0 {
            Task {
                let rows = await Task.detached(priority: .utility) { SystemStats.topProcesses() }.value
                guard self.showsProcesses else { return }
                self.processes = rows.map { row in
                    var row = row
                    row.canQuit = NSRunningApplication(processIdentifier: row.id)?.activationPolicy == .regular
                    return row
                }
            }
        }
        append(cpuPercent, to: &cpuHistory)
        append(memoryPercent, to: &memoryHistory)
        append(diskUsedPercent, to: &diskHistory)
    }

    private func append(_ value: Double, to history: inout [Double]) {
        history.append(value)
        if history.count > monitorHistoryLength { history.removeFirst(history.count - monitorHistoryLength) }
    }

    func quit(_ row: ProcessRow) {
        NSRunningApplication(processIdentifier: row.id)?.terminate()
    }
}
