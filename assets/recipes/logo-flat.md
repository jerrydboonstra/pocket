# logo-flat.png

No model run of its own: a script joins the pocket of step 3 of [logo](logo.md) to the phone of its step 4.

- script: `scripts/composite_phone.py` (needs Pillow; expects `r4-raw/r4-d1-1.png` and `tw-raw/tw-1.png`)
- inputs: `inputs/r4-d1-1-raw.png`, sha256 79cf2403de80a7ab74a3151a88a9aa6f403cc933c97b2d071ad5129e1420ab06; `inputs/tw-1-raw.png`, sha256 5b98b02bb21196f91ca0524d5e152b1b4bde3a6876ec25980f0d13b115a4d3a1
- output: `inputs/comp-1-raw.png`, sha256 42475318ef3c63a5c9d1a191c3fa379c06e8bdee751bbefd477654f0ff14688d
- then `scripts/cutout.py` (see [logo](logo.md)); the file in `assets/` has the same pixels, with extra PNG chunks removed
- prompts: those of [logo](logo.md), steps 1 to 4
