#!/bin/bash
# Builds Sweep in release mode and wraps it into build/Sweep.app,
# which you can drag into /Applications.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${VERSION:-1.0}"

# Optimized for size. By default it builds only for this Mac's chip, which keeps
# the app about half the size. UNIVERSAL=1 adds Intel too (make-dmg.sh does this).
FLAGS=(-c release -Xswiftc -Osize)
if [ "${UNIVERSAL:-0}" = "1" ]; then FLAGS+=(--arch arm64 --arch x86_64); fi
swift build "${FLAGS[@]}"
BIN="$(swift build "${FLAGS[@]}" --show-bin-path)/Sweep"

APP="build/Sweep.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Sweep"
strip -x "$APP/Contents/MacOS/Sweep"   # drop debug symbols the app doesn't need

# Optional app icon: put an AppIcon.icns in Resources/ at the project root.
ICON_KEY=""
if [ -f "Resources/AppIcon.icns" ]; then
  cp "Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
  ICON_KEY="<key>CFBundleIconFile</key><string>AppIcon</string>"
fi

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Sweep</string>
    <key>CFBundleDisplayName</key><string>Sweep</string>
    <key>CFBundleIdentifier</key><string>com.mileswjames.sweep</string>
    <key>CFBundleExecutable</key><string>Sweep</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$VERSION</string>
    $ICON_KEY
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

# Sign with your Developer ID if DEVELOPER_ID is set (needed for notarization),
# otherwise with an ad-hoc signature that only works on your own Mac.
if [ -n "${DEVELOPER_ID:-}" ]; then
  codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID" "$APP"
else
  codesign --force --sign - "$APP"
fi

echo "Built $APP"
