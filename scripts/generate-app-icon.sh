#!/usr/bin/env bash
# Renders the app icons from assets/app-icon/*.svg into the iOS and Mac asset catalogs.
# Needs rsvg-convert (brew install librsvg) and Python 3 with Pillow.
set -euo pipefail
cd "$(dirname "$0")/.."
src=assets/app-icon
ios=ios/Runsnext/Assets.xcassets/AppIcon.appiconset
mac=macos/RunsnextMac/Assets.xcassets/AppIcon.appiconset
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# iOS: full bleed, and App Store icons must not carry an alpha channel.
rsvg-convert -w 1024 -h 1024 "$src/runsnext-icon.svg" -o "$tmp/ios.png"
python3 -c 'import sys; from PIL import Image; Image.open(sys.argv[1]).convert("RGB").save(sys.argv[2])' "$tmp/ios.png" "$ios/AppIcon.png"

# Mac: render each size from the vector so small sizes stay crisp.
(cd "$src" && for size in 16 32 64 128 256 512 1024; do
  rsvg-convert -w "$size" -h "$size" runsnext-icon-mac.svg -o "$OLDPWD/$mac/AppIcon-$size.png"
done)
echo "Wrote $ios/AppIcon.png and $mac/AppIcon-{16..1024}.png"
