# shortcut-icon.png

- source: `assets/logo-light.png`, sha256 0eb0414e9d5a0a2dd0a3d125f1ea17e79a51cb63d7ea230588c1187a030add9b ([recipe](logo-light.md))
- command (ImageMagick 7.1.2-31), run from the repo root: `magick assets/logo-light.png -resize x820 -background white -gravity center -extent 1024x1024 -alpha remove -alpha off -strip PNG24:assets/shortcut-icon.png`
- prompt: none; no model made this file
