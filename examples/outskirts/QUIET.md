# The Unasked · The answer Vale swallows

Scene 26, immediately after Corin says “You wrote that down yourself.” This silent 5.5-second acting study covers the faces only. The monograph is an off-camera eyeline mark. The scripted room tone, valve drip and Corin’s exit are outside this test.

| Frames at 24 fps | Performance |
| --- | --- |
| 0–25 | Vale fixes on the cover, shifts his gaze along it, draws breath and starts to answer. |
| 26–59 | He checks himself, blinks and presses his lips shut. |
| 60–131 | Corin gives him three seconds. A small change of fixation, a blink and a tightening of the mouth carry the wait. |

## Rebuild

From the project root or extracted archive, use a separate new destination for each command.

```sh
bash examples/outskirts/quiet.sh test check-quiet
bash examples/outskirts/quiet.sh proof quiet-frames
bash examples/outskirts/quiet.sh render full-quiet
```

Tested with Linux x86-64, Nim 2.2.10, a C compiler, Embree 4, Cairo 2 ABI, Open Image Denoise 2 CPU, Bash, FFmpeg with libx264 and ffprobe. The proof renders seven selected frames. The full take defaults to 960 × 400, 22 samples per pixel and 21 workers. Allow about 145 MiB for uncompressed frames plus build and video space. For a quicker test prefix the command with `WIDTH=576 SPP=6 WORKERS=8`. Width must be divisible by 24. One sample time per frame keeps the shot cut sharp.

## Direct either actor in another scene

From another file in this directory, use the following with an existing sculpture. The mount is at the crown, metres, Y up and +Z forward. The world-space target stays put as the actor moves. Aim at marks in front of the eyes.

```nim
import sculpt
import ./players

proc listen(art:var Sculpture,body:Mount,listener:Point[World],seconds:float32) =
  let crown = body.child("Vale",moveBy(0,1.71,0)*yaw(radians(0.15)))
  var pose = expression(blink=blinkAt(seconds,0.85),concern=0.27,
    press=0.24*beat(0.18,0.42,0.69,1.26,seconds))
  pose[innerL] *= 0.58
  art.addCastHead(crown,edrinVale,pose,listener,readingGlasses=true)
```

[players.nim](players.nim) adds optional wire frames to the [shared cast](ENSEMBLE.md). Use `corinDace` for Corin. [quiet.nim](quiet.nim) owns the acting choices, shoulders, camera and light. [acting.nim](../../src/sculpt/acting.nim) and [coiffure.nim](../../src/sculpt/coiffure.nim) have no story dependencies.

- `expression` returns 34 weights in [0, 1]. Brow lift, brow lowering, lid closure, narrowing and nostril dilation have separate anatomical left and right controls. Lip parting, pressing, rounding and corner pull are bilateral. Jaw is a mouth-opening morph.
- `role.perform(pose)` starts from the bind cage for each sample. Geometry and UV islands subdivide separately. Shared positions and normals keep the jaw continuous across texture seams. Rest coordinates drive pore and fold shading. Margin anchors follow each blink.
- `addPerformance` takes a head-local target and finish for a new character. `addCastHead` converts the world mark through the whole mount hierarchy. Each globe turns independently and the upper lids follow downward gaze. `combedHair` fits a radial guide surface to a neutral head and returns a base and tapered curves. Build it once and attach both meshes to the head mount.

## Photograph a close-up

The library uses a 62 mm lens at f/3.75 with a 15 mm sensor height, a warm lamp, a cooler edge light, a low secondary emitter for reflected light and the engine’s AgX Punchy display transform. Vale looks down, so his secondary emitter sits below the camera. Corin’s sits near eye level. When changing a mark, check where the new lid position blocks the source. Make adjustments to the light in the scene. The eye material has zero emission.

The corneal surface rises 0.86 mm above the globe at its apex. The shader bends the view ray at that surface using an index of 1.376, then samples a recessed iris plane. Geometric reflections come from the glossy surface. The eye assumes a rigid, metre-scale head mount. It approximates the internal optics with one interface and shades the iris within the surface shader. The fine sweep on the lower lid represents a wet margin. Its nine anchors also place the lower lashes. Earlier bindings without a `lower-lids` section still work and omit these parts.

The skin shader compares each deformed point with the same point in the rest pose. Local displacement modulates the strength of folds under the eyes, on the brow and around the mouth. Pores, cheek colour, lip colour and crease positions stay attached to the skin as it moves. The groom starts from 21,200 strand candidates for Vale and 21,800 for Corin, thinning the roots at Vale’s temples, including fine, shorter hairs along the edge. The brighter hairs are mixed through the darker ones using deterministic per-strand variation.

For an optical regression, run the test command above. It checks the refracted ray against Snell’s law, the lack of emitted light from the eye, the lens response at grazing angles, movement of the forehead crease, left/right lid isolation, replay and the duration of the pause. Use the proof frames to inspect the open eyes, each blink and the edit. The second lighting setup below is useful for catching a lighting-dependent improvement.

## Exercise the range without a set

[audition.nim](audition.nim) uses the same players under diffuse studio light. Each row shows suspicion, surprise and a restrained smile. Vale goes without his reading glasses. The poses are independent of the screenplay.

```sh
nim c -r -d:release --path:src -o:audition examples/outskirts/audition.nim cast-range
ffmpeg -i cast-range/%04d.ppm -vf "tile=3x2:padding=4:color=0x11151a" -frames:v 1 Audition.png
```

[dentition.nim](../../src/sculpt/dentition.nim) uses a measured inner-lip landmark and jaw displacement per actor. The upper row stays fixed. Six lower teeth and a simple tongue travel with the jaw. The study omits these interior pieces when the lips are shut, so their object IDs exist only during frames 12–41. The audition keeps them present on every pose.

## Binding data

The player embeds the existing cast meshes, sparse action bindings and cropped skin texture tiles. Python is only needed for an optional offline rebake with Pillow and a local MPFB2 installation.

```sh
python3 -B examples/outskirts/bake_acting.py /path/to/mpfb2
```

The MakeHuman HM08 base, targets and old male and female diffuse skin materials come from the local CC0 MPFB2 assets. Material credits include Data Collection AB, Joel Palmius and Jonas Hauquier. [cast.json](cast.json) and [portraits.json](portraits.json) jointly define one rest shape per actor for close-ups and wide shots. The default acting bake writes both meshes and fitted hair along with the UVs, pigment tiles and facial controls. Use the [matched camera test](ENSEMBLE.md#check-an-identity) to compare the faces after an edit. The binding assumes HM08 vertex numbering and texture dimensions of 2048 × 2048.

## Limits

The thin spectacle panes reflect the room with an angle-dependent coating and transmit the view without magnification. The hair follows the skull. The coats share the [waist-up wardrobe](ENSEMBLE.md#check-the-wardrobe) and follow inhalation. The folds approximate expression through displacement, with no underlying tissue solver. This study has no phoneme timing, independent tongue articulation or hair dynamics. Check the wide-shot match, hairline, eye wetness and neck contact at delivery resolution before approving a close-up.
