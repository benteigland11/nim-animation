# Tovin Rell · The Unasked

An original two-second silent screen test at 24 fps. Rell checks an instrument, blinks and shifts his eyes before lifting his head. The flight deck is a lighting study. The cast bible specifies the jaw, cropped hair and faint brow mark. The brown eyes and skin tone are casting choices.

## Make another face

See [Facial binding](BINDING.md) for the automatic fit and its controls.

Save a module beside [adult.nim](adult.nim). The baked data is already here.

```nim
import ./adult

let courier = newFace(FaceShape(jaw: -0.36, hollow: -0.72,
  cheekbones: -0.45, noseTip: -0.47, lip:0.37, underEye:0.46),
  stubbleMm=0.8, lidLift=[0.08'f32,0.12'f32])

proc listen*(art:var Sculpture, head:Mount, mark:Point[World], seconds:float32) =
  let pose = expression(blink=blinkAt(seconds,0.55),frown=0.22)
  art.addCastHead(head,courier,pose,mark)
```

Cast once, then pose at any absolute time. The head origin is at the crown, Y up and +Z forward in metres. Place the target in front of the eyes. Hair, eye colour and style can be supplied to `newFace`. For a custom surface use `castFace` as in [tovin.nim](tovin.nim). Its scar and stubble are evaluated on the shaped rest face, so they follow expressions.

The 17 fields in [FaceShape](../../src/sculpt/casting.nim) default to zero. Each accepts a finite weight from −1 to +1. Positive jaw widens the chin, angular makes the head more rectangular, hollow removes cheek volume, noseDepth reduces projection, and noseTip raises the tip. See [bake_acting.py](bake_acting.py) for the full mapping. Negative values reverse the same displacement. The range check cannot guarantee anatomical combinations. Inspect the mouth seal, lids and hairline on each new actor. This legacy overload has fixed eye pivots and one pigment map. For paired shapes, adjustable eye spacing and a second adult foundation see [Cast a new adult face](AUDITION.md).

## Eyelids and stubble

Both `newFace` and `castFace` accept the following optional casting controls.

- `lidLift` gives the left and right upper lid offsets as fractions of the blink stroke, each from −0.25 to +0.25. Positive values raise the resting eyelid. The stroke is adjusted to reach the same closed position. This is separate from directing a blink.
- `stubbleMm` sets nominal beard length from zero to 4 mm. Zero skips the groom. At casting time the rig scatters hairs by surface area and stores their triangle and barycentric coordinates. Each pose reconstructs the roots from its deformed mesh. Keep subdivision level and topology fixed.
- The corneal shader uses per-eye signed distances from the posed lids to attenuate diffuse light at the margins. This approximates contact shading. Catchlights come from scene emitters. Skin and lip relief are evaluated at the bind coordinates so they move with the face.

Rell uses a 1.06 mm groom and resting lifts of 0.081 and 0.112. He starts with a downward glance, blinks, fixes on the horizon and makes a smaller second fixation. Compare frames 0, 11, 14, 36 and 47 to review the direction.

## Skin and eye finish

For another adult on this rig, select the two finishes independently.

```nim
let understudy = newFace(FaceShape(cheekbones:0.18), regionalFinish=true, eyeFinish=softFilm)
```

Rell uses the same controls after his scar and beard shading. For a custom material, call `regionalSkin(p,s)` last in the skin shader. It adds the middle roughness lift of 0.13 with two scales of variation, reduces the lift near the centre of the face and protects the coated lip margin. Soft regions in neutral head coordinates keep the cheeks, temples, under-eye skin and chin drier while preserving more sheen on the lids, forehead and nose. Pass `regions=0` to reproduce the middle study without those regional offsets. The masks assume the adult basis in metres with the eye line at `eyeY`.

The `softFilm` setting on `castFace` or `newFace` softens the lower waterline and the projected eye. It leaves iris pigment and pupil shape alone. In CPU RGB and spectral path lighting, `specularFromIor` derives base reflectance from a tear film index of 1.336. A weaker secondary coat retains a catchlight from the scene. Other actors keep `clearFilm` by default. A custom eye shader takes precedence, and the separate layered cornea still uses its own optics.

See [Recognition](RECOGNITION.md) for the moving light test. Render frame 40 at 1280 pixels and 64 samples for the eye detail.

## Render

Run from the repository or extracted archive root. Use Nim 2.2, a C compiler, Embree 4, Cairo 2 ABI and Open Image Denoise 2 CPU. Encoding uses FFmpeg with libx264. Use a fresh output directory.

```sh
nim c -d:release --path:src -o:rell examples/outskirts/rell.nim
./rell hero 1440 60 20 36
./rell portraits 944 30 19 48 49 50 51 52 63 99
./rell take 896 28 22 $(seq 0 47)
ffmpeg -framerate 24 -i take/%04d.ppm -frames:v 48 -c:v libx264 -crf 12 -preset slow -pix_fmt yuv420p -movflags +faststart Rell-fixation.mp4
nim c -r -d:release --path:src -o:test-casting tests/sculpt/casting.nim
```

The positional arguments are destination, width, samples per pixel, worker count and frame numbers. Frames 48–51 are square studio stills of Vale, Corin, Tovin and a recast of the adult basis. All share the same pose, lights, wardrobe and camera. The recast uses the default complexion without Rell's scar and stubble. Frames 52–99 repeat the flight-deck motion under studio lighting at a square aspect ratio.

The adult mesh, shape targets, expression units and middleage_african_male pigment are derived from the local CC0 MakeHuman HM08 and MPFB2 assets. See [Quiet](QUIET.md) for the original cast. Only rebuilding the shared basis needs Python, Pillow and the original asset library. Run `python3 -B examples/outskirts/bake_acting.py /path/to/mpfb2 --basis` to do that. Changing a character's proportions and shooting the result requires only the baked assets and native renderer.
