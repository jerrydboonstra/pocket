#!/usr/bin/env bash
# social-preview.png from social-preview.html: 1280 x 640, opaque, the image only.
# Google Chrome headless on a Mac (for the system font; CHROME names another binary) and ImageMagick 7.
set -euo pipefail
cd "$(dirname "$0")/../../.."
chrome="${CHROME:-/Applications/Google Chrome.app/Contents/MacOS/Google Chrome}"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
# The window is taller than the drawing, since headless Chrome keeps part of a window for itself; the crop takes it back.
"$chrome" --headless --disable-gpu --user-data-dir="$work/profile" --hide-scrollbars \
  --force-device-scale-factor=1 --window-size=1280,800 \
  --screenshot="$work/card.png" "file://$PWD/assets/recipes/social-preview.html"
magick "$work/card.png" -crop 1280x640+0+0 +repage -alpha off \
  -strip -define png:exclude-chunks=bKGD,cHRM,gAMA,tIME,tEXt,zTXt,iTXt,pHYs,sRGB,orNT "PNG24:assets/social-preview.png"
