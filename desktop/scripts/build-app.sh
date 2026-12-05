#!/usr/bin/env bash
# Builds Sundae.app from the Swift package: release build, app bundle with
# Info.plist and icon, ad-hoc code signature. Output: desktop/build/Sundae.app
#
#   ./scripts/build-app.sh            # build
#   ./scripts/build-app.sh --open     # build and launch
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="$(pwd)"
APP="$ROOT/build/Sundae.app"

swift build -c release --product Sundae
BIN="$(swift build -c release --product Sundae --show-bin-path)/Sundae"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Sundae"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"

if [[ -f "$ROOT/Resources/AppIcon.icns" ]]; then
  cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
  /usr/libexec/PlistBuddy -c "Add :CFBundleIconFile string AppIcon" "$APP/Contents/Info.plist" >/dev/null
fi

# Ad-hoc signature so Keychain access and Gatekeeper treat it as one app.
# For distribution, re-sign with a Developer ID and notarize.
codesign --force --sign "${SUNDAE_SIGN_IDENTITY:--}" --options runtime "$APP"

echo "Built $APP"
if [[ "${1:-}" == "--open" ]]; then
  open "$APP"
fi
