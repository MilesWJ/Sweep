#!/bin/bash
# Builds build/Sweep-<version>.dmg with Sweep.app and a shortcut to Applications.
#
#   ./scripts/make-dmg.sh
#       Unsigned DMG. Fine for your own Mac; friends get a Gatekeeper warning.
#
#   DEVELOPER_ID="Developer ID Application: Your Name (TEAMID)" \
#   NOTARY_PROFILE="sweep-notary" ./scripts/make-dmg.sh
#       Signed, notarized and stapled DMG that opens without warnings.
#       Needs a paid Apple Developer account (see README).
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${VERSION:-1.0}"
export VERSION
export UNIVERSAL=1   # friends may have Intel Macs
./scripts/make-app.sh

DMG="build/Sweep-$VERSION.dmg"
STAGE="build/dmg"
rm -rf "$STAGE" "$DMG"
mkdir -p "$STAGE"
cp -R build/Sweep.app "$STAGE/"
ln -s /Applications "$STAGE/Applications"

hdiutil create -volname "Sweep" -srcfolder "$STAGE" -ov -format UDZO "$DMG"
rm -rf "$STAGE"

if [ -n "${DEVELOPER_ID:-}" ]; then
  codesign --force --timestamp --sign "$DEVELOPER_ID" "$DMG"
  if [ -n "${NOTARY_PROFILE:-}" ]; then
    echo "Submitting to Apple for notarization (usually a few minutes)…"
    xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$DMG"
    spctl --assess --type open --context context:primary-signature -v "$DMG" || true
  fi
fi

echo "Built $DMG"
