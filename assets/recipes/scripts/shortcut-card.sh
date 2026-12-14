#!/usr/bin/env bash
# shortcut-card-light.png and shortcut-card-dark.png from shortcut-card.html: 360 x 232 CSS px at 2x, clear ground.
# Google Chrome headless on a Mac (for the system font; CHROME names another binary) and ImageMagick 7.
set -euo pipefail
cd "$(dirname "$0")/../../.."
chrome="${CHROME:-/Applications/Google Chrome.app/Contents/MacOS/Google Chrome}"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
for mode in light dark; do
  query=""
  [[ $mode == dark ]] && query="?dark"
  # The window is larger than the drawing, since headless Chrome will not go as narrow as 360; the crop takes it back.
  "$chrome" --headless --disable-gpu --user-data-dir="$work/profile-$mode" --hide-scrollbars \
    --force-device-scale-factor=2 --window-size=800,600 --default-background-color=00000000 \
    --screenshot="$work/$mode.png" "file://$PWD/assets/recipes/shortcut-card.html$query"
  magick "$work/$mode.png" -crop 720x464+0+0 +repage \
    -strip -define png:exclude-chunks=bKGD,cHRM,gAMA,tIME,tEXt,zTXt,iTXt,pHYs,sRGB,orNT "PNG32:assets/shortcut-card-$mode.png"
done
