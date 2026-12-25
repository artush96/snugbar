#!/bin/sh
# Builds and signs the app: scripts/build-app.sh dev|prod|release
#
# dev      debug build with its own bundle ID, so macOS keeps its permission and settings apart
# prod     optimised build for this Mac
# release  optimised build for Apple silicon and Intel, as a disk image and a zip for a GitHub release
#
# dev and prod use your own signing identity if you have one. Without it the app is signed ad hoc, and
# macOS asks for the permission again after every build.
#
# release needs a "Developer ID Application" certificate with its key in the keychain, and is then checked by Apple
# (notarized). The access for that is kept in the keychain too, once: xcrun notarytool store-credentials snugbar
# Without the certificate the release is signed ad hoc, and macOS blocks it until the user allows it. A development
# certificate is never used for it: it would put its owner's name in the download and doesn't satisfy Gatekeeper.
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

# The first valid identity of a kind.
identity_of() { security find-identity -v -p codesigning | awk -v kind="\"$1:" 'index($0, kind) {print $2; exit}'; }

stamp="--timestamp=none"
if [ "$flavour" = release ]; then
    identity="$(identity_of "Developer ID Application")"
    if [ -n "$identity" ]; then
        # Apple wants its own time in the signature.
        stamp="--timestamp"
        profile="${SNUGBAR_NOTARY_PROFILE:-snugbar}"
        if ! xcrun notarytool history --keychain-profile "$profile" > /dev/null; then
            echo "No access for notarization. See the top of this script." >&2
            exit 1
        fi
    else
        echo "No Developer ID certificate with its key found, signing ad hoc. This release is not notarized." >&2
        identity="-"
    fi
else
    # Always the same kind first: another signer means a new permission, and no update in place.
    identity="${SNUGBAR_SIGN_IDENTITY:-$(identity_of "Apple Development")}"
    [ -n "$identity" ] || identity="$(identity_of "Developer ID Application")"
    if [ -z "$identity" ]; then
        echo "No signing identity found, signing ad hoc. macOS will ask for the permission after every build." >&2
        identity="-"
    fi
fi

swift build "$@" --product Snugbar
swift build "$@" --product SnugbarLid
app="$folder/$name.app"
rm -rf "${app:?}"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Library/LaunchDaemons"
cp "$(swift build "$@" --show-bin-path)/Snugbar" "$app/Contents/MacOS/Snugbar"
cp "$(swift build "$@" --show-bin-path)/SnugbarLid" "$app/Contents/MacOS/SnugbarLid"
sed -e "s/@BUNDLE_ID@/$bundle_id/g" Resources/Lid.plist > "$app/Contents/Library/LaunchDaemons/$bundle_id.lid.plist"
plutil -lint -s "$app/Contents/Library/LaunchDaemons/$bundle_id.lid.plist"
cp Resources/AppIcon.icns LICENSE "$app/Contents/Resources/"
sed -e "s/@NAME@/$name/g" -e "s/@BUNDLE_ID@/$bundle_id/g" -e "s/@VERSION@/$(cat VERSION)/g" \
    Resources/Info.plist > "$app/Contents/Info.plist"
plutil -lint -s "$app/Contents/Info.plist"
codesign --force --options runtime --identifier "$bundle_id.lid" "$stamp" --sign "$identity" "$app/Contents/MacOS/SnugbarLid"
codesign --force --options runtime --entitlements Resources/Snugbar.entitlements "$stamp" --sign "$identity" "$app"
codesign --verify --strict "$app"
echo "Built $app"

if [ "$flavour" = release ]; then
    zip="Snugbar-$(cat VERSION).zip"
    dmg="Snugbar-$(cat VERSION).dmg"
    ditto -c -k --norsrc --keepParent "$app" "$folder/$zip"
    if [ "$identity" != "-" ]; then
        xcrun notarytool submit "$folder/$zip" --keychain-profile "$profile" --wait
        # Fails when Apple refused. The answer is kept in the app, so it also opens without a connection.
        xcrun stapler staple "$app"
        spctl --assess --type execute --verbose "$app"
        rm -f "$folder/$zip"
        ditto -c -k --norsrc --keepParent "$app" "$folder/$zip"
    fi
    # Made after the app got its answer from Apple, so the app in it has it, too.
    scripts/make-dmg.sh "$app" "$folder/$dmg"
    if [ "$identity" != "-" ]; then
        codesign --force "$stamp" --sign "$identity" "$folder/$dmg"
        xcrun notarytool submit "$folder/$dmg" --keychain-profile "$profile" --wait
        xcrun stapler staple "$folder/$dmg"
        spctl --assess --type open --context context:primary-signature --verbose "$folder/$dmg"
    fi
    for file in "$dmg" "$zip"; do
        (cd "$folder" && shasum -a 256 "$file" | tee "$file.sha256")
    done
fi
