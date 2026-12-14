# check-dome-button.png

A first drawing, one edit of it, then the cut-out.

## Step 1: first drawing (r2-a-2)

- run with: codex-cli 0.169.0 with its image_gen tool; image model, agent model, reasoning effort, size and other settings: not recovered
- inputs: none

```text
Use the $imagegen image generation tool to make this image. A square 1:1 logo: one single big round push button, the kind found on an arcade cabinet or a game-show buzzer, as a clean studio 3D product render. A tall glossy bright red dome sits in a short, wide cobalt-blue cylindrical collar, like a red ball resting in a blue cup. Seen from a three-quarter view slightly above, so the red dome is a large circle and the blue collar shows as a thick ring below and around it. The red is pure signal red and the blue is deep cobalt, the same red and blue as the lenses of paper 3D glasses. One small crisp white oval highlight on the upper left of the dome, smooth soft shading, a faint soft contact shadow directly beneath. The button is centred and fills about 70 percent of the frame. Pure flat white background filling the whole square edge to edge, no border, no frame, no rounded corners. Only two colours on the object, red and blue, with simple bold shapes that still read as a red circle in a blue ring when shrunk to 16 pixels. No hand, no finger, no phone, no screen, no cable, no panel, no text, no letters, no numbers, no symbols on the button, no other objects. Save it as ./r2-a-2.png. Save the generated image as it is: no resizing, cropping or recolouring. Reply with the file path only.
```

## Step 2: edit

- run with: codex-cli 0.169.0 with its image_gen tool; image model, agent model, reasoning effort, size and other settings: not recovered
- inputs: `inputs/r2-a-2.png`, sha256 4548cec3c3ffec40214d259cd9340b8379ebf240af10be423e8393d7e29d7024 (the output of step 1)

```text
Use the $imagegen image generation tool (the image_gen tool) to make a new square 1:1 logo branching from the attached image. Keep what makes it this mark: one big glossy signal-red dome push button sitting in a short, wide, glossy cobalt-blue cylindrical collar, the same clean studio 3D product render, the same three-quarter view from slightly above, the same small crisp white oval highlight on the upper left of the dome. Change one idea: the dome now carries one thick, bold, rounded white check mark, as if inlaid in the red plastic and wrapped over the curve of the dome, centred on the face of the dome and large enough to span about half its width. Only red, blue and white on the object. Background and framing: the object alone on a perfectly flat, uniform, pure chroma green #00FF00 background that fills the whole square edge to edge, with no gradient, no vignette, no cast shadow, no ground shadow, no contact shadow and no reflection. No green and no teal anywhere in the object itself. The object is centred and fills about 88 percent of the square frame in its longer direction, with a little green margin on every side; it must not touch or cross any edge of the frame. Bold simple shapes that still read at 32 and 16 pixels, on white and on near-black. No words, no letters, no numbers, no hand, no finger, no phone, no other objects. Save it as ./r3-a2-1.png. Save the generated image as it is: no resizing, cropping, recolouring or background removal. Reply with the file path only.
```

## Cut-out

`scripts/cutout-r3.py`, sha256 98e88493f89a49d9378dd1f1536b171929d6d807f3b1df2a0e124bbfc2268682: the version before `scripts/cutout.py` gained its edge band. Run on the green-ground image of step 2 it gives the same pixels as the file in `assets/`; `cutout.py` does not. It reads `r3-raw/r3-a2-1.png` beside it, writes `phone/r3-a2-1.png` (that folder must exist) and needs Pillow (version: not recovered). The green-ground image of step 2 is not in this repo.
