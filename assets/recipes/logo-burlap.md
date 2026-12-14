# logo-burlap.png

One model edit of the flat logo, then the cut-out.

- run with: codex-cli 0.169.0 (`codex exec --sandbox workspace-write`), agent model gpt-5.6-sol, reasoning effort medium; image model, size and other settings: not recovered
- first attached image: `inputs/comp-1-raw.png`, sha256 42475318ef3c63a5c9d1a191c3fa379c06e8bdee751bbefd477654f0ff14688d (see [logo-flat](logo-flat.md))
- second attached image, the cloth reference: `inputs/ref-burlap.png`, sha256 ac871251bb6791bcbf05048ed8f57b145d48c493e86e6fd2993dd47d3091046b (called `use-burlap-480` in [how the references were made](cat-reference.md))
- cut-out: `scripts/cutout.py` (see [logo](logo.md))

## Prompt

```text
Use the $imagegen image generation tool (the image_gen tool) to edit the FIRST attached image: a flat logo mark of a patch pocket with a small phone standing in it. The SECOND attached image is only a reference for the pocket's cloth, top and stitching; never take its cat, its shape or its background. Keep exactly from the first image: the phone, its dark frame, cream screen and orange check mark, unchanged; the pocket's shape, size and place, its dashed stitch line; the cream outline around the whole mark; the flat solid chroma-green background, perfectly even, no shadow, no texture; same framing. No cat, no text. Rich, tactile detail in the cloth. Change only the pocket's cloth, top band and stitching: natural burlap, coarse open-weave jute in its own warm tan colour; the stitching in deep space blue #003049 heavy thread; the top is a rough turned-over burlap cuff with a frayed, unravelled edge and a few loose jute threads hanging from it. Match the second image's fabric, colours and details closely. Use no green on the pocket. Return it as a square image. Save it as ./fab-burlap.png. Reply with the file path only.
```
