# shortcut-icon.png

- source: the 708x986 `assets/logo-light.png` at tag v1.1.0, sha256 0eb0414e9d5a0a2dd0a3d125f1ea17e79a51cb63d7ea230588c1187a030add9b (the file today is 312x434, made by [this recipe](logo-light.md))
- command (ImageMagick 7.1.2-31), run from the repo root: `s=$(mktemp -d) && git show v1.1.0:assets/logo-light.png > "$s/logo-light.png" && magick "$s/logo-light.png" -resize x820 -background white -gravity center -extent 1024x1024 -alpha remove -alpha off -strip PNG24:assets/shortcut-icon.png`
- prompt: none; no model made this file
