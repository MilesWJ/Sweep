# Sweep

**[Download the latest version](https://github.com/MilesWJ/Sweep/releases/latest)**: open the `.dmg` and drag Sweep into Applications.
The first time you open it, go to System Settings → Privacy & Security and click **Open Anyway** (Sweep isn't notarized by Apple yet).

A native macOS cleaner in SwiftUI, in the spirit of CleanMyMac.

The look is deliberately minimal: one 14 pt system font, primary and muted text, no boxes or
borders, and a full-width layout with each page's intro and actions in a left column and the
content spread across the rest of the window. It follows the system's light or dark appearance.
Switch pages from the top navigation or with ⌘1 to ⌘5.

It has five screens:

| Screen | What it does |
|---|---|
| **Dashboard** | Startup disk usage, a one-click Smart Scan, and a tile for each tool |
| **System Junk** | Finds app caches, logs, developer caches (Xcode DerivedData, npm, Gradle) and old `.dmg`/`.pkg` installers in Downloads |
| **Large & Old Files** | Lists files over 50 MB in your home folder, filtered by size, age or Downloads |
| **Uninstaller** | Lists every removable app with its leftover files. Tick apps (or drag one in from Finder) to move each to the Trash with its support files, caches and preferences |
| **System Monitor** | Live CPU, memory and disk charts, the busiest processes, and an optional menu bar readout |

## Run it

You need macOS 13 or later and Xcode 15 or later (or the Xcode Command Line Tools).

**In Xcode:** open `Package.swift`, choose the **Sweep** scheme and **My Mac**, then press **⌘R**.

**From Terminal:**

```bash
swift run                 # build and launch
./scripts/make-app.sh     # build a standalone build/Sweep.app you can drag into Applications
```

## Share it as a .dmg

Publishing a release on GitHub (**Releases → Draft a new release**, with a tag like `v1.1`) makes
GitHub build the `.dmg` on a Mac and attach it to that release (see `.github/workflows/release.yml`).
Install instructions to paste into the release are in `.github/release-notes.md`. To build one yourself:

```bash
./scripts/make-dmg.sh                 # build/Sweep-1.0.dmg (set VERSION=1.1 for later releases)
```

The DMG holds `Sweep.app` and an Applications shortcut, and the app inside is universal (Apple silicon
and Intel). Built this way it is **unsigned**: on a friend's Mac, macOS blocks the first launch. They
can still open it from **System Settings → Privacy & Security → Open Anyway**, then enter their password.

To make it open with no warning, sign and notarize it:

1. Join the Apple Developer Program (paid, yearly).
2. In Xcode → Settings → Accounts → Manage Certificates, add a **Developer ID Application** certificate.
3. Create an app-specific password at appleid.apple.com, then save it for the notary tool once:
   ```bash
   xcrun notarytool store-credentials sweep-notary \
     --apple-id you@example.com --team-id TEAMID --password app-specific-password
   ```
4. Build:
   ```bash
   DEVELOPER_ID="Developer ID Application: Your Name (TEAMID)" \
   NOTARY_PROFILE="sweep-notary" ./scripts/make-dmg.sh
   ```
   `security find-identity -v -p codesigning` lists the exact certificate name.

The app icon is `Resources/AppIcon.icns`, made from `Resources/AppIcon.svg`. Replace both to change it.

## Permissions

macOS will ask for access the first time Sweep reads Downloads, Documents or Desktop. Allow it.
To let Sweep see everything, including other apps' containers, add it under
**System Settings → Privacy & Security → Full Disk Access**. If you launch with `swift run`, the
permission belongs to Terminal or Xcode instead of Sweep.

## Safety

- **Nothing is deleted outright.** Every removal goes to the Trash (`FileManager.trashItem`, or
  `NSWorkspace.recycle` for apps, which asks for your password like Finder does). You can put
  anything back until you empty the Trash.
- `SafetyGuard` refuses anything outside your home folder or `/Applications`, and refuses
  top-level folders such as `~/Library`, `~/Documents` or `/Applications` themselves.
- Apple's own caches (`com.apple.*`) are skipped, and so are apps macOS protects (like Safari).
- Every clean-up asks for confirmation first, and the uninstaller won't remove an app that is running.
- The large-file scan skips `~/Library`, hidden files and the inside of packages such as the Photos
  library, so the system and app data stay out of the list.

## Project layout

```
Sources/Sweep/
├── App/            SweepApp (menu bar icon, window, background behavior), ContentView (header, navigation)
├── Shared/         Theme (type, layout and shared views), FileUtilities (sizes, Trash, safety checks)
└── Features/
    ├── Dashboard/
    ├── Junk/           JunkScanner and model, JunkView
    ├── LargeFiles/     LargeFileScanner and model, LargeFilesView
    ├── Uninstaller/    AppScanner and model, UninstallerView
    └── Monitor/        SystemMonitor (Mach host statistics and ps), MonitorView
```

Each feature has a scanner that does file work off the main thread, and an `ObservableObject` model
that the view reads.

## Staying light

- Closing the window frees it and all scan results; Sweep then lives only in the menu bar.
- In the background it reads just the CPU, every 2 seconds, and only if the CPU is shown next to
  the menu bar icon. Turn that off and it does no work at all until you click the icon.
- Process lists are read only while the Monitor page is open.
- No third-party code or extra frameworks; the app is built optimized for size and stripped.
  `make-app.sh` builds for your Mac's chip only; `make-dmg.sh` builds a universal app for sharing.

## Ideas for next steps

- A duplicate-file finder (group by size, then hash)
- Scheduled scans with a notification when junk passes a threshold
