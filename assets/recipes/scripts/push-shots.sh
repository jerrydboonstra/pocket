#!/usr/bin/env bash
# push-*.png: the four "What it looks like" pictures, cut from 1668x2388 iPad screenshots and scrubbed.
# Since 2026-12-03 none of its pictures is in use: scripts/push-captures.sh makes all five from iPhone captures. The screenshots
# are not kept: outside the cuts they show private things. Only the pixels inside the cuts are copied.
# usage: push-shots.sh <banner.png> <opened.png> <menu.png> <result.png> [outdir, default assets]
# Google Chrome headless on a Mac (for the system font; CHROME names another binary) and ImageMagick 7.
set -euo pipefail
[[ $# -ge 4 ]] || { echo "usage: push-shots.sh <banner> <opened> <menu> <result> [outdir]" >&2; exit 2; }
chrome="${CHROME:-/Applications/Google Chrome.app/Contents/MacOS/Google Chrome}"
out=${5:-$(dirname "$0")/../..}
mkdir -p "$out"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cp "$1" "$work/banner.png"; cp "$2" "$work/opened.png"; cp "$3" "$work/menu.png"; cp "$4" "$work/result.png"

# cut <source> <x> <y> <w> <h> <file>: a plain rectangle of a source
cut() { magick "$work/$1" -crop "$4x$5+$2+$3" +repage -strip "$work/$6"; }
cut banner.png 280 19 1110 202 banner-cut.png
cut opened.png 20 296 970 104 opened-body.png   # the message alone: no header, sender or date
cut menu.png 336 30 996 862 menu-cut.png
# result: the third line (the owner's own setup) is blanked: its rows become a blend of the row above and the row below
cut result.png 336 30 996 485 result-whole.png
cut result.png 336 179 996 1 row-above.png
cut result.png 336 236 996 1 row-below.png
magick "$work/row-above.png" "$work/row-below.png" -append -filter Triangle -resize '996x56!' "$work/blank.png"
magick "$work/result-whole.png" "$work/blank.png" -geometry +0+150 -composite -strip "$work/result-cut.png"

# draw <name> <w> <h> <radius> <body html>
draw() {
  cat > "$work/$1.html" <<HTML
<!doctype html><meta charset="utf-8"><style>
html,body{margin:0;background:transparent}
#c{position:relative;width:$2px;height:$3px;border-radius:$4px;overflow:hidden;font-family:-apple-system,BlinkMacSystemFont,sans-serif}
img{position:absolute;display:block}
div div{position:absolute;white-space:nowrap}
</style><div id="c">$5</div>
HTML
  "$chrome" --headless --disable-gpu --user-data-dir="$work/profile-$1" --hide-scrollbars --force-device-scale-factor=1 \
    --window-size=1600,1200 --default-background-color=00000000 --screenshot="$work/$1.shot.png" "file://$work/$1.html" 2>"$work/chrome.log" || { cat "$work/chrome.log" >&2; exit 1; }
  magick "$work/$1.shot.png" -crop "$2x$3+0+0" +repage -strip \
    -define png:exclude-chunks=bKGD,cHRM,gAMA,tIME,tEXt,zTXt,iTXt,pHYs,sRGB,orNT "PNG32:$out/push-$1.png"
}

# The redrawn words: the pictures came from a shortcut with another name; pocket's push uses the shortcut's name.
draw banner 1110 202 50 '<img src="banner-cut.png" style="left:0;top:0">
<div style="left:122px;top:56px;width:520px;height:40px;background:#212121"></div>
<div style="left:127px;top:55px;font-size:34px;line-height:42px;font-weight:700;color:#ececec">Pocket: approve a command</div>'
draw opened 1010 316 36 '<div style="left:0;top:0;width:1010px;height:316px;background:#242426"></div>
<img src="opened-body.png" style="left:20px;top:92px">
<div style="left:33px;top:28px;font-size:39px;line-height:48px;font-weight:700;color:#c4c4c7">Pocket: approve a command</div>
<div style="left:33px;top:236px;font-size:37px;line-height:46px;font-weight:700;color:#3273bc;text-decoration:underline">Open in Pocket</div>'
draw menu 996 862 78 '<img src="menu-cut.png" style="left:0;top:0">'
draw result 996 485 78 '<img src="result-cut.png" style="left:0;top:0">'
