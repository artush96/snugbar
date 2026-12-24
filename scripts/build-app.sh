#!/bin/sh
# Builds and signs the app: scripts/build-app.sh dev|prod
#
# The two flavours have different bundle IDs, so macOS keeps separate permissions and settings.
# Signing with a real identity matters: with ad hoc signing macOS forgets the permission on every build.
set -eu
cd "$(dirname "$0")/.."

case "${1:-dev}" in
dev) name="ZonePad Dev" bundle_id="app.zonepad.mac.dev" config="debug" ;;
prod) name="ZonePad" bundle_id="app.zonepad.mac" config="release" ;;
*) echo "usage: $0 dev|prod" >&2; exit 64 ;;
esac

identity="${ZONEPAD_SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk '/Apple Development|Developer ID Application/ {print $2; exit}')}"
if [ -z "$identity" ]; then
    echo "No signing identity found. Add one in Xcode > Settings > Accounts, or set ZONEPAD_SIGN_IDENTITY." >&2
    exit 1
fi

swift build -c "$config" --product ZonePad
app="build/$name.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$(swift build -c "$config" --show-bin-path)/ZonePad" "$app/Contents/MacOS/ZonePad"
sed -e "s/@NAME@/$name/g" -e "s/@BUNDLE_ID@/$bundle_id/g" -e "s/@VERSION@/$(cat VERSION)/g" \
    Resources/Info.plist > "$app/Contents/Info.plist"
plutil -lint -s "$app/Contents/Info.plist"
codesign --force --options runtime --timestamp=none --sign "$identity" "$app"
codesign --verify --strict "$app"
echo "Built $app"
