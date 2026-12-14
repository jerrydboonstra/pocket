# logo-light-glen-check.png

One model edit of the flat logo, then the cut-out.

- run with: codex-cli 0.169.0 (`codex exec --sandbox workspace-write`), agent model gpt-5.6-sol, reasoning effort medium; image model, size and other settings: not recovered
- first attached image: `inputs/comp-1-raw.png`, sha256 42475318ef3c63a5c9d1a191c3fa379c06e8bdee751bbefd477654f0ff14688d (see [logo-flat](logo-flat.md))
- second attached image, the cloth reference: `inputs/ref-light-glen-check.png`, sha256 3939beaebc399c800cabe6ac025b4d0c5e9339ff00598996f5169bb205199de7 (called `use-glen-light-480` in [how the references were made](cat-reference.md))
- cut-out: `scripts/cutout.py` (see [logo](logo.md))

## Prompt

```text
Use the $imagegen image generation tool (the image_gen tool) to edit the FIRST attached image: a flat logo mark of a patch pocket with a small phone standing in it. The SECOND attached image is only a reference for the pocket's cloth, top and stitching; never take its cat, its shape or its background. Keep exactly from the first image: the phone, its dark frame, cream screen and orange check mark, unchanged; the pocket's shape, size and place, its dashed stitch line; the cream outline around the whole mark; the flat solid chroma-green background, perfectly even, no shadow, no texture; same framing. No cat, no text. Rich, tactile detail in the cloth. Change only the pocket's cloth, top band and stitching: a light glen check, a papaya whip #FDF0D5 ground with a fine deep space blue #003049 Prince of Wales check, the stitching in deep space blue #003049, the folded top cuff in the same light cloth. Match the second image's fabric, colours and details closely. Use no green on the pocket. Return it as a square image. Save it as ./fab-glenlight.png. Reply with the file path only.
```
