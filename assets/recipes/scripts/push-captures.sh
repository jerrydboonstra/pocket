#!/usr/bin/env bash
# push-banner.png, push-opened.png, push-menu.png, push-full.png, push-result.png: Pocket's own UI, cut from the owner's
# 2026-12-27 iPhone captures (1170x2532, dark mode, Pocket 1.1.0) of one demo ask: the banner, the opened message, the
# card, the full view and the result. The captures are not kept: outside the cuts they show the status bar, the
# app header and the rest of the screen. Only the pixels inside the cuts are copied, converted from the capture's
# Display P3 to sRGB, the corners outside each rounded card are made clear, and all image metadata is stripped.
# The opened message is the one picture redrawn: the push application's name is painted over and written again as
# Pocket by redraw-text.swift, and its sender icon is replaced with the Pocket icon cut from the previous
# push-opened.png, which is assets/push-opened.png at tag v1.1.0 (git show v1.1.0:assets/push-opened.png > <file>).
# The pictures are not resized: to show them at one scale, width = pixel width / 1170 x the full-screen width.
# usage: push-captures.sh <banner> <opened> <card> <full> <result> <v1.1.0 push-opened.png> [outdir, default assets]
# ImageMagick 7 and macOS's swift.
set -euo pipefail
[[ $# -ge 6 ]] || { echo "usage: push-captures.sh <banner> <opened> <card> <full> <result> <v1.1.0 push-opened.png> [outdir]" >&2; exit 2; }
here=$(cd "$(dirname "$0")" && pwd)
out=${7:-$here/../..}
srgb='/System/Library/ColorSync/Profiles/sRGB Profile.icc'
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
# no chunk but the image's own (-orient undefined drops the orNT chunk a capture's orientation leaves):
# tests/unit-readme-images.sh checks it
skip=bKGD,cHRM,gAMA,tIME,tEXt,zTXt,iTXt,pHYs,sRGB,orNT,iCCP,eXIf

# card <capture> <w> <h> <x> <y> <radius> <file>: a cut, its corners made round and clear, the colour under the clear
# corners set to none too (-alpha background), so the cut-away screen is not kept there.
card() {
  magick "$1" -profile "$srgb" -alpha off -orient undefined -strip "PNG24:$work/in.png"
  magick "$work/in.png" -crop "$2x$3+$4+$5" +repage \
    \( -size "$2x$3" xc:black -fill white -draw "roundrectangle 1,1 $(($2 - 2)),$(($3 - 2)) $6,$6" \) \
    -alpha off -compose CopyOpacity -composite -depth 8 -background none -alpha background -orient undefined -strip \
    -define "png:exclude-chunks=$skip" "PNG32:$out/$7"
}
card "$1" 1110 511 30 792 100 push-banner.png
card "$3" 1122 1062 24 120 150 push-menu.png
card "$4" 1170 910 0 171 44 push-full.png
card "$5" 1122 1520 24 120 150 push-result.png

# the opened message: the application's name and icon
magick "$2" -profile "$srgb" -alpha off -orient undefined -strip "PNG24:$work/in.png"
swift "$here/redraw-text.swift" "$work/in.png" "$work/named.png" <<'OPS'
fill 46 319 112 112 000000
fill 190 576 900 74 000000
text 205 631 63 medium 7F7F7F From Pocket on 12/27/26 at
OPS
magick "$work/named.png" \( "$6" -crop 110x110+32+49 +repage -background white -alpha remove \
  \( -size 110x110 xc:black -fill white -draw "circle 55,55 55,7" \) -alpha off -compose CopyOpacity -composite \) \
  -compose Over -geometry +46+319 -composite -alpha off "PNG24:$work/icon.png"
# a thin grey outline
magick "$work/icon.png" -alpha off -crop 1120x1200+14+270 +repage \
  -fill none -stroke '#48484A' -strokewidth 4 -draw "roundrectangle 2,2 1117,1197 56,56" -stroke none \
  \( -size 1120x1200 xc:black -fill white -draw "roundrectangle 2,2 1117,1197 56,56" \) \
  -alpha off -compose CopyOpacity -composite -depth 8 -background none -alpha background -orient undefined -strip \
  -define "png:exclude-chunks=$skip" "PNG32:$out/push-opened.png"
