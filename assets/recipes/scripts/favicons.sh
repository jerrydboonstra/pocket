#!/usr/bin/env bash
# favicon-32.png and favicon-16.png from logo.png: scaled to 30 and 14 px inside a clear 1 px border. ImageMagick 7, run from the repo root.
set -euo pipefail
for s in 32:30 16:14; do
  magick assets/logo.png -filter Lanczos -resize "${s#*:}x${s#*:}" -background none -gravity center -extent "${s%:*}x${s%:*}" \
    -strip -define png:exclude-chunks=bKGD,cHRM,gAMA,tIME,tEXt,zTXt,iTXt,pHYs,sRGB,orNT "PNG32:assets/favicon-${s%:*}.png"
done
