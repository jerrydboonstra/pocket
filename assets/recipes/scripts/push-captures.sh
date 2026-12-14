#!/usr/bin/env bash
# push-banner.png, push-opened.png, push-menu.png, push-full.png, push-result.png: Pocket's own UI, cut from the owner's
# 2026-12-11 iPhone captures (1170x2532) of two demo asks: the card, the full view and the result from the first, the
# banner and the opened message from the second. The captures are not kept: outside the cuts they show another
# app's chat, other shortcuts and the status bar. Only the pixels inside the cuts are copied, converted from the
# capture's Display P3 to sRGB, the corners outside each rounded card are made clear, and all image metadata is stripped.
# Names that are not for a public page are painted over and written again in the same font by redraw-text.swift: the
# session and item names become mac:build-bot and release-check, and the push application's name becomes Pocket, with
# the Pocket sender icon taken from the owner's 2026-12-03 capture of the push app's message view.
# usage: push-captures.sh <banner> <opened> <card> <full> <result> <icon capture> [outdir, default assets]
# The captures, by the file each was on 2026-12-11: banner IMG_0077, opened IMG_0078, card IMG_0073, full IMG_0074,
# result IMG_0076; the icon capture is 13-pocket-message-view-2026-12-03.
# ImageMagick 7 and macOS's swift.
set -euo pipefail
[[ $# -ge 6 ]] || { echo "usage: push-captures.sh <banner> <opened> <card> <full> <result> <icon capture> [outdir]" >&2; exit 2; }
here=$(cd "$(dirname "$0")" && pwd)
out=${7:-$here/../..}
srgb='/System/Library/ColorSync/Profiles/sRGB Profile.icc'
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
# no chunk but the image's own (-orient undefined drops the orNT chunk a capture's orientation leaves):
# tests/unit-readme-images.sh checks it
skip=bKGD,cHRM,gAMA,tIME,tEXt,zTXt,iTXt,pHYs,sRGB,orNT,iCCP,eXIf

i=0
for f in "$1" "$2" "$3" "$4" "$5" "$6"; do
  i=$((i + 1))
  magick "$f" -profile "$srgb" -alpha off -orient undefined -strip "PNG24:$work/$i.png"
done

# the opened message: the application's name and icon, and the who line
swift "$here/redraw-text.swift" "$work/2.png" "$work/opened.png" <<'OPS'
fill 46 319 112 112 FFFFFF
fill 190 396 900 76 FFFFFF
text 205 451 64.5 regular 7F7F7F From Pocket on 12/11/26 at
fill 30 830 1120 190 FFFFFF
text 50 894 73 regular 222222 mac:build-bot · release-check ·
text 50 981 73 regular 222222 11:51
OPS
magick "$work/opened.png" \( "$work/6.png" -crop 110x110+46+319 +repage \
  \( -size 110x110 xc:black -fill white -draw "circle 55,55 55,6" \) -alpha off -compose CopyOpacity -composite \) \
  -compose Over -geometry +46+319 -composite -alpha off "PNG24:$work/opened-icon.png"

# the full view: who asked
swift "$here/redraw-text.swift" "$work/4.png" "$work/full.png" <<'OPS'
fill 0 566 1170 46 FFFFFF
text 16 604 46 medium 000000 from mac:build-bot on release-check
OPS

# the result: the What line takes two lines where the capture's took three, so the card below it moves up one line
swift "$here/redraw-text.swift" "$work/5.png" "$work/result.png" <<'OPS'
fill 60 180 1050 262 E1E9EB
text 92 244 71 semibold 000000 What: mac:build-bot on
text 92 330 71 semibold 000000 release-check: ran (exit 0)
OPS
magick "$work/result.png" \( -clone 0 -crop 1170x360+0+0 +repage \) \( -clone 0 -crop "1170x2085+0+447" +repage \) \
  -delete 0 -append "PNG24:$work/result-short.png"

# card <source> <w> <h> <x> <y> <mask: x0,y0 x1,y1> <radius> <file> [edge]: a rectangle, its corners cut round to clear,
# the colour under the clear corners set to none too (-alpha background), so the cut-away screen is not kept there.
# edge draws a thin grey outline, for a white card, whose corners would not show on a white page.
card() {
  local edge=()
  [[ ${9:-} != edge ]] || edge=(-compose Over -fill none -stroke '#D0D7DE' -strokewidth 4 -draw "roundrectangle $6 $7,$7")
  magick "$1" -alpha off -crop "$2x$3+$4+$5" +repage ${edge[@]+"${edge[@]}"} -stroke none \
    \( -size "$2x$3" xc:black -fill white -draw "roundrectangle $6 $7,$7" \) \
    -alpha off -compose CopyOpacity -composite -depth 8 -background none -alpha background -orient undefined -strip -define "png:exclude-chunks=$skip" "PNG32:$out/$8"
}
card "$work/1.png" 1121 366 25 121 "2,2 1118,363" 92 push-banner.png
card "$work/opened-icon.png" 1120 945 14 270 "2,2 1117,942" 56 push-opened.png edge
# the dialogs start 8 px below their top, under the status bar's back label
card "$work/3.png" 1122 1137 24 128 "2,0 1119,1134" 124 push-menu.png
card "$work/full.png" 1170 590 0 172 "2,2 1167,587" 48 push-full.png edge
card "$work/result-short.png" 1122 1334 24 128 "2,0 1119,1330" 124 push-result.png
