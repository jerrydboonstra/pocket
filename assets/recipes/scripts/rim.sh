#!/usr/bin/env bash
# Makes logo-light.png and logo-dark.png from logo.png. Needs ImageMagick 7. Run from the repo root.
# Light page (#ffffff): the cream outer rim is repainted deep blue. Only cream within RIM px of the transparent
# ground changes; alpha, stitches and screen are untouched. Dark page (#0d1117): the cream rim already reads, so
# logo-dark.png is logo.png, only cropped. Both are cropped to the same box (CROP), the mark plus 8 px, so the
# README can set the mark's width over the heading. The resize to SIZE is the last step, after the crop.
set -euo pipefail
src=assets/logo.png
RIM=17            # px at 1024, a little wider than the cream rim
COLOUR='#003049'  # deep space blue
CROP=708x986+158+19
SIZE=312x434      # the README shows the mark at width 104; this is 3x, so it stays sharp on a phone
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
magick "$src" -alpha extract "$t/alpha.png"
magick "$t/alpha.png" -threshold 50% -morphology Erode "Disk:$RIM" -negate "$t/band.png"
magick "$src" -alpha off -channel R -separate -level 25%,90% "$t/cream.png"   # blue and charcoal have little red
magick "$t/band.png" "$t/cream.png" -compose Multiply -composite "$t/mask.png"
magick "$src" -alpha off \( -clone 0 -fill "$COLOUR" -colorize 100 \) "$t/mask.png" -compose Over -composite \
  "$t/alpha.png" -alpha off -compose CopyOpacity -composite -crop "$CROP" +repage -resize "$SIZE!" \
  -strip -define png:exclude-chunks=bKGD,cHRM,gAMA,tIME,tEXt,zTXt,iTXt,pHYs,sRGB,orNT PNG32:assets/logo-light.png
magick "$src" -crop "$CROP" +repage -resize "$SIZE!" -strip -define png:exclude-chunks=bKGD,cHRM,gAMA,tIME,tEXt,zTXt,iTXt,pHYs,sRGB,orNT PNG32:assets/logo-dark.png
