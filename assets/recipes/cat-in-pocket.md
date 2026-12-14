# cat-in-pocket.png

A first drawing, one edit of it, then the cut-out.

## Step 1: first drawing (r2-a-3)

- run with: codex-cli 0.169.0 with its image_gen tool; image model, agent model, reasoning effort, size and other settings: not recovered
- inputs: none

```text
Use the $imagegen image generation tool to make this image. A square 1:1 logo: a bold flat emblem of one sewn patch pocket, like the chest pocket of a work shirt, seen straight on and centred, filling about 65 percent of the frame. The pocket is one solid deep indigo-blue shape: straight top edge, straight vertical sides, and a bottom that comes to a shallow centred point, with gently rounded corners. A single line of thick warm cream stitches, as evenly spaced short dashes, runs just inside the two sides and the pointed bottom, and a plain folded hem band runs across the top. Rising out of the top opening of the pocket, exactly centred, is one plain bright coral-orange disc, half of it showing above the pocket edge and half hidden inside, like a sun rising or a coin peeking out. Smooth soft airbrushed light and shade on the pocket, lighter at the upper left and deeper at the lower right, with a fine paper grain. Only three colours: indigo, coral orange and cream. Shapes are big and simple so the mark still reads as a blue pocket with an orange half circle on top when shrunk to 16 pixels. Plain flat warm off-white ground filling the whole square edge to edge, no border, no frame, no rounded corners. No dots, no stipple, no halftone, no button, no flap, no shirt, no fabric around the pocket, no phone, no hand, no text, no letters, no numbers, no other objects. Save it as ./r2-a-3.png. Save the generated image as it is: no resizing, cropping or recolouring. Reply with the file path only.
```

## Step 2: edit

- run with: codex-cli 0.169.0 with its image_gen tool; image model, agent model, reasoning effort, size and other settings: not recovered
- inputs: `inputs/r2-a-3.png`, sha256 51e86f11cd712520da6dcb3ea26f744a816c6b96cc535d728c570a8dbe23c08f (the output of step 1)

```text
Use the $imagegen image generation tool (the image_gen tool) to make a new square 1:1 logo branching from the attached image. Keep the pocket exactly as it is in the attached image: one sewn patch pocket seen straight on and centred, a solid deep indigo-blue shape with a straight top, straight vertical sides and a bottom that comes to a shallow centred point, gently rounded corners, a plain folded hem band across the top, one line of thick warm cream dashed stitches just inside the two sides and the pointed bottom, the same smooth soft airbrushed shading and fine paper grain. Change one thing only: remove the orange half disc completely, and in its place put the top of a cat's head peeking out of the pocket, centred: a plain flat bright coral-orange shape with a rounded head top and two big pointed triangular ears, showing only from the eyes up, the rest hidden inside the pocket behind the hem band. Two large simple solid indigo oval eyes sit just above the pocket edge, looking straight ahead, and each ear has a small cream triangle inside it. No nose, no mouth, no whiskers, no paws, no fur texture: a bold simple silhouette about as wide as two thirds of the pocket. Only three colours in the object: indigo, coral orange and cream. Shapes are big and simple so the mark still reads when shrunk to 32 pixels. Background: replace the off-white ground with a perfectly flat, uniform, pure chroma green #00FF00 background filling the whole square edge to edge, with no gradient, no vignette, no cast shadow, no ground shadow, no reflection, no border and no frame. No green or teal anywhere in the object itself. Framing: the whole object (pocket plus what sticks out of it) is centred and fills about 88 percent of the square frame in its longer direction, with a little green margin on every side; it must not touch or cross any edge of the frame. No words, no letters, no numbers, no phone, no hand, no shirt, no fabric around the pocket, no other objects. Save it as ./r3-a3-3.png. Save the generated image as it is: no resizing, cropping, recolouring or background removal. Reply with the file path only.
```

## Cut-out

`scripts/cutout-r3.py`, sha256 98e88493f89a49d9378dd1f1536b171929d6d807f3b1df2a0e124bbfc2268682: the version before `scripts/cutout.py` gained its edge band. Run on the green-ground image of step 2 it gives the same pixels as the file in `assets/`; `cutout.py` does not. It reads `r3-raw/r3-a3-3.png` beside it, writes `phone/r3-a3-3.png` (that folder must exist) and needs Pillow (version: not recovered). The green-ground image of step 2 is not in this repo.
