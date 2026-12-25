#!/bin/sh
# Puts a built app into a disk image, next to a link to Applications: scripts/make-dmg.sh <app> <image>
# scripts/build-app.sh release calls it, and signs the image afterwards.
set -eu
[ $# -eq 2 ] || { echo "usage: $0 <app> <image>" >&2; exit 64; }
app="$1" image="$2"
work="$(mktemp -d)"
trap 'rm -rf "${work:?}"' EXIT
ditto "$app" "$work/$(basename "$app")"
ln -s /Applications "$work/Applications"
hdiutil create -quiet -ov -volname "$(basename "$app" .app)" -srcfolder "$work" -fs HFS+ -format UDZO "$image"
hdiutil verify -quiet "$image"
echo "Built $image"
