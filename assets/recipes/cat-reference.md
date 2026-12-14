# How the cloth references were made

The eight `inputs/ref-*.png` pictures are cat-in-pocket drawings. Below are the kept facts and prompts of the runs behind them, oldest first. Two of the first run's inputs are here: `style-23a.png` is `inputs/style-23a.png`, sha256 6637fb10f5ad5212e12816f5e4c87bb9f1ef63f6dcc69013d08040886e4e9dfc, and `pocket-r3-a3-3.png` has the same pixels as `assets/cat-in-pocket.png` ([recipe](cat-in-pocket.md)). The other images these runs took as inputs, or made on the way, are not in this repo. Names and sha256 below are as the original notes give them, for the original files.

- `c-glen`, `c-canvas`, `c-fleece`: the `f-*` run of that fabric with the base picture's cat pasted back by `composite.py`
- `c3-houndstooth`, `c3-seersucker`: the same, from the `f3-*` run
- `use-glen-light-480`: the `c2-glen-light` composite (from `f2-glen-light`) at 480 px
- `use-gingham-480`, `use-burlap-480`: the `f2-*` render itself scaled with `sips -Z 480`, with no paste-back (byte for byte on the original files)

## Scripts

The local steps these notes name. Each needs Python with Pillow (version: not recovered).

- `scripts/recolour.py`, sha256 78acad87b46d48713113b8c5d5d72afeb46e2467f8f59171d3936fc3015f59aa: greys the teal glow, or recolours the stitching: `recolour.py <in> <out> <hex or none>`.
- `scripts/repocket.py`, sha256 cac6ac8654e02ab7a1fc352fa25e51e81218a43d4fb3ca3cebf987fddee396b3: recolours the pocket and its stitching: `repocket.py <in> <out> <pocket hex> <stitch hex>`.
- `scripts/composite.py`, sha256 cd570061843ae489f64854a02c138ebe27ae0ca3fad99826ea7e14989b7cf813: pastes a box of one image onto another: `composite.py <original> <edit> <out> --box=X,Y,W,H`. It is the imagegen skill's script (jerrydboonstra/skills-for-agents, MIT, Copyright (c) 2026 Jerry D. Boonstra) as it stood on 2026-11-28.

## base picture (grid)

- kind: local recolour (no generator), one image per line of grid/pairs.txt
- made: 2026-11-28 with repocket.py
- parent: c4-teal-noglow (c2-felt-grey-teal.png with the teal glow greyed by recolour.py)
- inputs:
  - c4-teal-noglow.png sha256 b6c6229e36182d648de00d8c52871da50a49aa2ba65bad6a008c825a4f1bdffa
- command: python repocket.py c4-teal-noglow.png grid/<id>.png <pocket hex> <stitch hex>

## c1-cat-in-pocket

- kind: new from two inputs
- made: 2026-11-28 with codex-cli 0.169.0
- inputs:
  - style-23a.png sha256 6637fb10f5ad5212e12816f5e4c87bb9f1ef63f6dcc69013d08040886e4e9dfc
  - pocket-r3-a3-3.png sha256 3912e4dd774ad291c7d0972f86b3f2b0cce7d71f4d690068845cd5c05c5caed6

```text
Use the $imagegen image generation tool (the image_gen tool) to make one new square 1:1 illustration from the two attached images. Style, from the first image (the cats in boxes): the same black ink stipple (pointillist dot) drawing on the same plain off-white background #F7F6F1, teal-green eyes as the only colour, no outlines beyond the stipple, no ground line, no cast shadows beyond stippled shading. Subject, from the second image: its pocket shape, a flat patch pocket with a folded-over top band, straight sides, a pointed bottom and a dashed stitch line just inside its edge, drawn in the same stipple as grey ink cloth (no blue, no orange). Peeking out over the pocket's top band: the striped tabby from the first image, drawn the same way, only its head and two front paws showing, paws resting on the band, looking up with its teal eyes, as the orange cat peeks out of the pocket in the second image. The pocket is centred and fills about 80 percent of the frame height. No text, no letters, no numbers, no phone, no hand, no other objects. Save it as ./c1-cat-in-pocket.png. Reply with the file path only.
```

## c2-felt-grey-teal

- kind: edit
- made: 2026-11-28 with codex-cli 0.169.0
- parent: c1-cat-in-pocket
- inputs:
  - c1-cat-in-pocket.png sha256 e96b733fef2e71b4f5ad729746735a1c35c159d1a9083c8b214692f3d269836f
  - pocket-r3-a3-3.png sha256 3912e4dd774ad291c7d0972f86b3f2b0cce7d71f4d690068845cd5c05c5caed6

```text
Use the $imagegen image generation tool (the image_gen tool) to make one new square 1:1 illustration from the two attached images. The cat, from the first image: the same striped tabby peeking out over the pocket's top band, drawn the same way in black ink stipple with teal-green eyes #6CABA0, only its head and two front paws showing, paws resting on the band. The pocket, from the second image: the same flat patch pocket shape and soft, fuzzy felt fabric texture, with a folded-over top band, straight sides, a pointed bottom and a dashed stitch line just inside its edge, drawn as felt (not stipple). Colours of the pocket: grayscale felt, a mid warm grey #8C8A85 body with a lighter grey #B9B7B1 top band, and teal #5C9E91 for the dashed stitch line and one small teal highlight along the top band's edge. Background: plain off-white #F7F6F0, no shadow. The pocket is centred and fills about 80 percent of the frame height. No text, no letters, no phone, no hand, no other objects. Save it as ./c2-felt-grey-teal.png. Reply with the file path only.
```

## f-glen

- kind: edit
- made: 2026-11-28 with codex-cli 0.160.0
- parent: grid/README
- inputs:
  - grid/p1-space-whip.png sha256 d1c35b6ef82f08adc83a445cda68f0f730da15dcdcf82d190df61825a164e54d

```text
Keep exactly: the striped tabby cat peeking over the pocket's top band, drawn in black ink stipple with teal-green eyes, its head and two front paws resting on the band, unchanged; the pocket's exact shape, size and place (a flat patch pocket with a folded-over top band, straight sides, a pointed bottom, a dashed stitch line just inside its edge); the plain off-white background #F7F6F0 with no shadow; same framing. Change only the pocket's fabric: a glen check (Prince of Wales check) suiting cloth in deep space blue #003049 with a fine papaya whip #FDF0D5 check, the stitching in papaya whip #FDF0D5, the top band in the same cloth. Use the image_gen tool. Return it at 1254x1254. Save it as ./f-glen.png. Reply with the file path only.
```

## f2-glen-light

- kind: edit
- made: 2026-11-28 with codex-cli 0.169.0
- parent: f-glen
- inputs:
  - f-glen.png sha256 774af3122927cafc5396f2f231fb2d06cb341cfdaa7c2004e9f570033ba9eda8

```text
Use the $imagegen image generation tool (the image_gen tool) to edit the attached image. Keep exactly: the striped tabby cat peeking over the pocket's top, drawn in black ink stipple with teal-green eyes, its head and two front paws resting on the pocket's top edge, unchanged; the pocket's exact shape, size and place (a flat patch pocket with straight sides, a pointed bottom and a dashed stitch line just inside its edge); the plain off-white background #F7F6F0 with no shadow; same framing. Rich, tactile detail in the cloth, like a close product photo of real fabric. Change only the colours of the glen check: make it a light glen check, a papaya whip #FDF0D5 ground with a fine deep space blue #003049 Prince of Wales check, the stitching in deep space blue #003049; keep the folded-over top cuff exactly as it is, in the same light cloth. Return it at 1254x1254. Save it as ./f2-glen-light.png. Reply with the file path only.
```

## f2-gingham

- kind: edit
- made: 2026-11-28 with codex-cli 0.169.0
- parent: grid/README
- inputs:
  - base.png sha256 d1c35b6ef82f08adc83a445cda68f0f730da15dcdcf82d190df61825a164e54d

```text
Use the $imagegen image generation tool (the image_gen tool) to edit the attached image. Keep exactly: the striped tabby cat peeking over the pocket's top, drawn in black ink stipple with teal-green eyes, its head and two front paws resting on the pocket's top edge, unchanged; the pocket's exact shape, size and place (a flat patch pocket with straight sides, a pointed bottom and a dashed stitch line just inside its edge); the plain off-white background #F7F6F0 with no shadow; same framing. Rich, tactile detail in the cloth, like a close product photo of real fabric. Change only the pocket's fabric and its top: a classic country gingham with larger squares (about twice the size of a small gingham), in brick red #C1121F and papaya whip #FDF0D5, no black; the stitching in papaya whip #FDF0D5; in place of the folded band, a country-style top: a soft gathered ruffle of the same gingham along the pocket's top edge, the cat's paws resting on the ruffle. Return it at 1254x1254. Save it as ./f2-gingham.png. Reply with the file path only.
```

## f2-burlap

- kind: edit
- made: 2026-11-28 with codex-cli 0.169.0
- parent: grid/README
- inputs:
  - base.png sha256 d1c35b6ef82f08adc83a445cda68f0f730da15dcdcf82d190df61825a164e54d

```text
Use the $imagegen image generation tool (the image_gen tool) to edit the attached image. Keep exactly: the striped tabby cat peeking over the pocket's top, drawn in black ink stipple with teal-green eyes, its head and two front paws resting on the pocket's top edge, unchanged; the pocket's exact shape, size and place (a flat patch pocket with straight sides, a pointed bottom and a dashed stitch line just inside its edge); the plain off-white background #F7F6F0 with no shadow; same framing. Rich, tactile detail in the cloth, like a close product photo of real fabric. Change only the pocket's fabric and its top: natural burlap, coarse open-weave jute in its own warm tan colour; the stitching in deep space blue #003049 heavy thread; the top is a rough, turned-over burlap cuff with a frayed, unravelled edge, loose jute threads hanging from it, the cat's paws resting on the frayed cuff. Return it at 1254x1254. Save it as ./f2-burlap.png. Reply with the file path only.
```

## f2-houndstooth

- kind: edit
- made: 2026-11-28 with codex-cli 0.169.0
- parent: grid/README
- inputs:
  - base.png sha256 d1c35b6ef82f08adc83a445cda68f0f730da15dcdcf82d190df61825a164e54d

```text
Use the $imagegen image generation tool (the image_gen tool) to edit the attached image. Keep exactly: the striped tabby cat peeking over the pocket's top, drawn in black ink stipple with teal-green eyes, its head and two front paws resting on the pocket's top edge, unchanged; the pocket's exact shape, size and place (a flat patch pocket with straight sides, a pointed bottom and a dashed stitch line just inside its edge); the plain off-white background #F7F6F0 with no shadow; same framing. Rich, tactile detail in the cloth, like a close product photo of real fabric. Change only the pocket's fabric and its top: a large, bold houndstooth (big teeth, about four times a small houndstooth) in deep space blue #003049 and papaya whip #FDF0D5; the stitching in papaya whip #FDF0D5; the top is a plain deep space blue #003049 wool band edged with thin brick red #C1121F piping along its upper and lower edges, the cat's paws resting on the band. Return it at 1254x1254. Save it as ./f2-houndstooth.png. Reply with the file path only.
```

## f3-houndstooth

- kind: edit
- made: 2026-11-28 with codex-cli 0.169.0
- parent: f2-houndstooth
- inputs:
  - f2-houndstooth.png sha256 f4d5b21d842077e28c0c601177c230246f32cabfa770e1ac886a12229c6dd6e8

```text
Use the $imagegen image generation tool (the image_gen tool) to edit the attached image. Keep exactly: the striped tabby cat peeking over the pocket's top, its head and two front paws resting on the pocket's top edge, unchanged; the pocket's exact shape, size and place, its pointed bottom and dashed stitch line; the top cuff or band exactly as it is in shape; the plain off-white background #F7F6F0 with no shadow; same framing. Rich, tactile detail in the cloth. Change only: the houndstooth becomes a classic pure black #000000 and pure white #FFFFFF houndstooth, very high contrast, no cream, no blue, no red anywhere on the pocket; the check slightly smaller than now (about three quarters of its current size); the top band in plain black wool with no piping; the stitching in white. Return it at 1254x1254. Save it as ./f3-houndstooth.png. Reply with the file path only.
```

## f-seersucker

- kind: edit
- made: 2026-11-28 with codex-cli 0.160.0
- parent: grid/README
- inputs:
  - grid/p1-space-whip.png sha256 d1c35b6ef82f08adc83a445cda68f0f730da15dcdcf82d190df61825a164e54d

```text
Keep exactly: the striped tabby cat peeking over the pocket's top band, drawn in black ink stipple with teal-green eyes, its head and two front paws resting on the band, unchanged; the pocket's exact shape, size and place (a flat patch pocket with a folded-over top band, straight sides, a pointed bottom, a dashed stitch line just inside its edge); the plain off-white background #F7F6F0 with no shadow; same framing. Change only the pocket's fabric: a seersucker cloth with narrow puckered vertical stripes of deep space blue #003049 and papaya whip #FDF0D5, the stitching in papaya whip #FDF0D5, the top band in the same cloth. Use the image_gen tool. Return it at 1254x1254. Save it as ./f-seersucker.png. Reply with the file path only.
```

## f3-seersucker

- kind: edit
- made: 2026-11-28 with codex-cli 0.169.0
- parent: f-seersucker
- inputs:
  - f-seersucker.png sha256 ee6a29b835b2148010e4851a177484f9d65bac7cb5cbebf7af451dfb33f3a3e6

```text
Use the $imagegen image generation tool (the image_gen tool) to edit the attached image. Keep exactly: the striped tabby cat peeking over the pocket's top, its head and two front paws resting on the pocket's top edge, unchanged; the pocket's exact shape, size and place, its pointed bottom and dashed stitch line; the top cuff or band exactly as it is in shape; the plain off-white background #F7F6F0 with no shadow; same framing. Rich, tactile detail in the cloth. Change only: the seersucker becomes a classic blue and white seersucker, puckered stripes of mid blue #3A6EA5 and white #FFFFFF, no grey or black; keep its cuff and stitching in the same blue and white scheme. Return it at 1254x1254. Save it as ./f3-seersucker.png. Reply with the file path only.
```

## f-canvas

- kind: edit
- made: 2026-11-28 with codex-cli 0.160.0
- parent: grid/README
- inputs:
  - grid/p1-space-whip.png sha256 d1c35b6ef82f08adc83a445cda68f0f730da15dcdcf82d190df61825a164e54d

```text
Use the $imagegen image generation tool (the image_gen tool) to edit the attached image. Keep exactly: the striped tabby cat peeking over the pocket's top, drawn in black ink stipple with teal-green eyes, its head and two front paws resting on the pocket's top edge, unchanged; the pocket's exact shape, size and place (a flat patch pocket with straight sides, a pointed bottom and a dashed stitch line just inside its edge); the plain off-white background #F7F6F0 with no shadow; same framing. Change only the pocket's fabric and its top: a heavy workwear oiled duck canvas in deep space blue #003049, with the slightly waxed sheen and coarse weave of a work-jacket canvas, double-row stitching in papaya whip #FDF0D5; the top band is a contrast band of tan leather-look trim with one small brass button on it at the centre, between the cat's paws. Return it at 1254x1254. Save it as ./f-canvas.png. Reply with the file path only.
```

## f-fleece

- kind: edit
- made: 2026-11-28 with codex-cli 0.160.0
- parent: grid/README
- inputs:
  - grid/p1-space-whip.png sha256 d1c35b6ef82f08adc83a445cda68f0f730da15dcdcf82d190df61825a164e54d

```text
Use the $imagegen image generation tool (the image_gen tool) to edit the attached image. Keep exactly: the striped tabby cat peeking over the pocket's top, drawn in black ink stipple with teal-green eyes, its head and two front paws resting on the pocket's top edge, unchanged; the pocket's exact shape, size and place (a flat patch pocket with straight sides, a pointed bottom and a dashed stitch line just inside its edge); the plain off-white background #F7F6F0 with no shadow; same framing. Change only the pocket's fabric and its top: a soft, thick fleece in deep space blue #003049 with a fuzzy pile, the stitching in papaya whip #FDF0D5; in place of the folded top band, a chunky open zipper runs across the pocket's top edge in papaya whip #FDF0D5 with a big pull tab, the cat peeking out of the open zipper with its paws on the zipper. Return it at 1254x1254. Save it as ./f-fleece.png. Reply with the file path only.
```
