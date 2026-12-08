# Sweep

A minimal Mac cleaner built with SwiftUI.

**[Download Sweep](https://github.com/MilesWJ/Sweep/releases/latest)**

## Features

- **System Junk**: clears caches, logs and old installers.
- **Large & Old Files**: finds big files and files you haven't opened in a year.
- **Uninstaller**: removes apps along with the files they leave behind.
- **System Monitor**: shows CPU, memory, disk and the busiest apps.

Everything Sweep removes goes to the Trash, so you can put it back.

## Install

1. Download the `.dmg` from [Releases](https://github.com/MilesWJ/Sweep/releases/latest) and open it.
2. Drag Sweep into Applications.
3. The first time you open it, go to **System Settings → Privacy & Security** and click **Open Anyway**.

For complete scans, add Sweep under **System Settings → Privacy & Security → Full Disk Access**.

Requires macOS 13 or later.

## Build from source

You need Xcode or the Xcode Command Line Tools.

```bash
swift run                # run Sweep
./scripts/make-app.sh    # build Sweep.app
./scripts/make-dmg.sh    # build Sweep.dmg
```

Publishing a release on GitHub builds the `.dmg` and attaches it automatically.

---

Created by Miles James.
