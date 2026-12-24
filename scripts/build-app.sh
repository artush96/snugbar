#!/bin/sh
# Builds and signs the app: scripts/build-app.sh dev|prod|release
#
# dev      debug build with its own bundle ID, so macOS keeps its permission and settings apart
# prod     optimised build for this Mac
# release  optimised build for Apple silicon and Intel, zipped for a GitHub release
#
# dev and prod use your own signing identity if you have one. Without it the app is signed ad hoc, and
# macOS asks for the permission again after every build. release is always ad hoc, because a personal
# development certificate would put its owner's name in the download and doesn't satisfy Gatekeeper.
set -eu
cd "$(dirname "$0")/.."

flavour="${1:-dev}"
name="Snugbar" bundle_id="app.snugbar.mac" folder="build"
case "$flavour" in
dev) name="Snugbar Dev" bundle_id="app.snugbar.mac.dev"; set -- -c debug ;;
prod) set -- -c release ;;
release) folder="build/release"; set -- -c release --arch arm64 --arch x86_64 ;;
*) echo "usage: $0 dev|prod|release" >&2; exit 64 ;;
esac

if [ "$flavour" = release ]; then
    identity="-"
else
    identity="${SNUGBAR_SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk '/Apple Development|Developer ID Application/ {print $2; exit}')}"
    if [ -z "$identity" ]; then
        echo "No signing identity found, signing ad hoc. macOS will ask for the permission after every build." >&2
        identity="-"
    fi
fi

swift build "$@" --product Snugbar
app="$folder/$name.app"
rm -rf "${app:?}"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build "$@" --show-bin-path)/Snugbar" "$app/Contents/MacOS/Snugbar"
cp Resources/AppIcon.icns LICENSE "$app/Contents/Resources/"
sed -e "s/@NAME@/$name/g" -e "s/@BUNDLE_ID@/$bundle_id/g" -e "s/@VERSION@/$(cat VERSION)/g" \
    Resources/Info.plist > "$app/Contents/Info.plist"
plutil -lint -s "$app/Contents/Info.plist"
codesign --force --options runtime --entitlements Resources/Snugbar.entitlements --timestamp=none --sign "$identity" "$app"
codesign --verify --strict "$app"
echo "Built $app"

if [ "$flavour" = release ]; then
    zip="Snugbar-$(cat VERSION).zip"
    ditto -c -k --norsrc --keepParent "$app" "$folder/$zip"
    (cd "$folder" && shasum -a 256 "$zip" | tee "$zip.sha256")
fi
