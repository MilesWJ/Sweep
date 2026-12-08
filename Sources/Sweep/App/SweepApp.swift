import SwiftUI
import AppKit
import Combine
import ServiceManagement

/// Which page the main window shows. Shared so the menu bar icon can jump to Overview.
@MainActor
final class AppRouter: ObservableObject {
    @Published var section: SidebarSection = .dashboard
}

@main
struct SweepApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // The main window and the menu bar icon are managed by AppDelegate,
        // so the app keeps running in the menu bar after the window is closed.
        Settings { EmptyView() }
            .commands {
                // No settings window, so drop the empty Settings… menu item.
                CommandGroup(replacing: .appSettings) {}
                CommandGroup(after: .newItem) {
                    Button("Close Window") { NSApp.keyWindow?.performClose(nil) }
                        .keyboardShortcut("w")
                }
            }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let junk = JunkModel()
    let large = LargeFilesModel()
    let apps = UninstallerModel()
    let monitor = SystemMonitor()
    let router = AppRouter()

    private var window: NSWindow?
    private var statusItem: NSStatusItem?
    private var cancellables = Set<AnyCancellable>()

    static let showCPUKey = "showCPUInMenuBar"

    // MARK: App lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        setUpStatusItem()
        showMainWindow(page: .dashboard)
    }

    private var menuBarCPUEnabled: Bool {
        UserDefaults.standard.object(forKey: Self.showCPUKey) as? Bool ?? true
    }

    /// Closing the window leaves Sweep running in the menu bar.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    /// Clicking the Dock icon (or opening the app again) brings the window back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { showMainWindow(page: router.section) }
        return true
    }

    // MARK: Main window

    func showMainWindow(page: SidebarSection) {
        router.section = page
        if window == nil { window = makeWindow() }
        monitor.windowOpen = true
        NSApp.setActivationPolicy(.regular)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func makeWindow() -> NSWindow {
        let content = ContentView()
            .environmentObject(junk)
            .environmentObject(large)
            .environmentObject(apps)
            .environmentObject(monitor)
            .environmentObject(router)
            .frame(minWidth: 1100, minHeight: 700)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1440, height: 900),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Sweep"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false   // ARC frees it once `self.window` lets go
        window.contentView = NSHostingView(rootView: AnyView(content))
        window.delegate = self
        window.center()
        window.setFrameAutosaveName("SweepMainWindow")
        return window
    }

    /// With the window closed, Sweep lives only in the menu bar: the Dock icon goes,
    /// the window and its views are freed, and scan results are dropped (the next
    /// open scans again), so it uses as little memory as possible in the background.
    func windowWillClose(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        monitor.windowOpen = false
        junk.reset()
        large.reset()
        apps.reset()
        AppIconCache.clear()
        DispatchQueue.main.async { [weak self] in self?.window = nil }
    }

    // MARK: Menu bar icon

    private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.image = BroomIcon.template()
            button.imagePosition = .imageLeading
            button.toolTip = "Sweep"
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        statusItem = item

        // Optional CPU reading next to the icon.
        monitor.menuBarCPU = menuBarCPUEnabled
        monitor.$cpuPercent
            .removeDuplicates { Int($0.rounded()) == Int($1.rounded()) }
            .sink { [weak self] cpu in self?.updateStatusTitle(cpu: cpu) }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .sink { [weak self] _ in
                guard let self else { return }
                self.monitor.menuBarCPU = self.menuBarCPUEnabled
                self.updateStatusTitle(cpu: self.monitor.cpuPercent)
            }
            .store(in: &cancellables)
    }

    private func updateStatusTitle(cpu: Double) {
        let title = menuBarCPUEnabled ? " \(Int(cpu.rounded()))%" : ""
        if statusItem?.button?.title != title { statusItem?.button?.title = title }
    }

    /// Left click opens Sweep on the Overview page. Right click shows a small menu.
    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            showStatusMenu()
        } else {
            showMainWindow(page: .dashboard)
        }
    }

    private func showStatusMenu() {
        let menu = NSMenu()

        let open = NSMenuItem(title: "Open Sweep", action: #selector(openFromMenu), keyEquivalent: "")
        open.target = self
        menu.addItem(open)

        let login = NSMenuItem(title: "Open at Login", action: #selector(toggleOpenAtLogin), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)

        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Sweep", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))

        statusItem?.menu = menu
        statusItem?.button?.performClick(nil)
        statusItem?.menu = nil   // so the next left click opens the app again
    }

    @objc private func openFromMenu() {
        showMainWindow(page: .dashboard)
    }

    /// Works for the built Sweep.app (not when started with `swift run`).
    @objc private func toggleOpenAtLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Couldn't change Open at Login"
            alert.informativeText = "This works once Sweep is built as an app and placed in Applications. (\(error.localizedDescription))"
            alert.runModal()
        }
    }
}

/// The broom from the app icon, drawn as a template image so the menu bar
/// tints it for light and dark mode.
enum BroomIcon {
    static func template() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            // Same tilt and offset as the app icon (drawn on a 1024 grid, scaled down).
            let s: CGFloat = 16.0 / 632.0
            context.translateBy(x: 9 + 47 * s, y: 9 - 29 * s)
            context.rotate(by: 35 * .pi / 180)
            context.translateBy(x: -9, y: -9)

            func p(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
                NSPoint(x: 9 + (x - 512) * s, y: 1 + (y - 190) * s)
            }

            NSColor.black.setFill()
            // Handle
            NSBezierPath(roundedRect: NSRect(x: 9 - 0.75, y: p(0, 190).y, width: 1.5, height: (580 - 190) * s),
                         xRadius: 0.75, yRadius: 0.75).fill()
            // Band
            NSBezierPath(roundedRect: NSRect(x: p(452, 0).x, y: p(0, 566).y, width: 120 * s, height: 1.2),
                         xRadius: 0.4, yRadius: 0.4).fill()
            // Bristles
            let head = NSBezierPath()
            head.move(to: p(458, 624))
            head.line(to: p(566, 624))
            head.line(to: p(646, 822))
            head.line(to: p(378, 822))
            head.close()
            head.fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Sweep"
        return image
    }
}
