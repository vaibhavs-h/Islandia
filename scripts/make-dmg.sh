#!/bin/bash
# Builds a DMG of the Islandia app: dist/Islandia-<version>.dmg
#
#   scripts/make-dmg.sh            use the release build that already exists
#   scripts/make-dmg.sh --build    run `flutter build macos --release` first
#   scripts/make-dmg.sh --publish  also copy the DMG to web/public/downloads/Islandia.dmg, the file
#                                  the website serves (then update DOWNLOAD in web/src/content/copy.ts)
#   (the flags can be combined)
#
# Signing (optional environment variables; without them the app is signed ad hoc, which runs
# on any Mac but shows macOS's "can't verify the developer" warning):
#   SIGN_IDENTITY   e.g. "Developer ID Application: Your Name (TEAMID)"
#                   signs the app with the hardened runtime and signs the DMG
#   NOTARY_PROFILE  a profile saved with `xcrun notarytool store-credentials`;
#                   needs SIGN_IDENTITY; sends the DMG to Apple and staples the result
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILT="$ROOT/app/build/macos/Build/Products/Release/islandia.app"

BUILD=0; PUBLISH=0
for arg in "$@"; do
  case "$arg" in
    --build) BUILD=1 ;;
    --publish) PUBLISH=1 ;;
    *) echo "Unknown option: $arg" >&2; exit 1 ;;
  esac
done
if [[ $BUILD == 1 ]]; then
  (cd "$ROOT/app" && flutter build macos --release)
fi
[[ -d "$BUILT" ]] || { echo "No release build at $BUILT. Run with --build." >&2; exit 1; }

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$BUILT/Contents/Info.plist")"
DIST="$ROOT/dist"
DMG="$DIST/Islandia-$VERSION.dmg"
STAGE="$(mktemp -d)/Islandia"
trap 'rm -rf "$(dirname "$STAGE")"' EXIT
mkdir -p "$STAGE" "$DIST"

# The app, named the way people should see it, next to a shortcut to Applications.
ditto "$BUILT" "$STAGE/Islandia.app"
if [[ -n "${SIGN_IDENTITY:-}" ]]; then
  codesign --force --deep --options runtime --timestamp \
    --entitlements "$ROOT/app/macos/Runner/Release.entitlements" -s "$SIGN_IDENTITY" "$STAGE/Islandia.app"
else
  codesign --force --deep -s - "$STAGE/Islandia.app"
fi
codesign --verify --deep --strict "$STAGE/Islandia.app"
ln -s /Applications "$STAGE/Applications"

rm -f "$DMG"
hdiutil create -volname "Islandia" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG" >/dev/null

if [[ -n "${SIGN_IDENTITY:-}" ]]; then
  codesign --force --timestamp -s "$SIGN_IDENTITY" "$DMG"
  if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$DMG"
  fi
fi

if [[ $PUBLISH == 1 ]]; then
  mkdir -p "$ROOT/web/public/downloads"
  cp "$DMG" "$ROOT/web/public/downloads/Islandia.dmg"
  echo "Published to web/public/downloads/Islandia.dmg"
fi

echo "Built $DMG ($(du -h "$DMG" | cut -f1))"
shasum -a 256 "$DMG"
