# Window test

Corin holds the lens for five seconds. A broad daylight panel at camera left, a soft direct source and a low room return stay fixed. The light itself is outside the crop. The 86 mm lens stays focused at 0.934 m. There is no audio, dialogue or edit. A single blink peaks at frame 57. The breathing cycle moves the collar and head. The cast's existing reflexes supply small changes in fixation, lid tension and lip pressure.

## Rebuild

From the repository root with Nim, Embree, Open Image Denoise and FFmpeg installed, use a fresh output directory. Width should be a multiple of eight for the 4:3 YUV420 export. Defaults are 640 by 480, 14 samples per pixel, 24 frames per second, 120 frames.

```sh
bash examples/outskirts/window.sh /tmp/corin-window
```

The standalone executable accepts a list of frame numbers for faster review. To compare tissue alone, use the same build, actor, frame, resolution, sampling, lens, light, shading and denoising. The two high-resolution renders below are independent of the movie frames.

```sh
cd /tmp/corin-window
KEEP_LINEAR=1 BASELINE=1 ./window control 1280 32 12 0
KEEP_LINEAR=1 ./window treatment 1280 32 12 0
./window blink 640 14 12 55 56 57 58 59 60 61 119
```

Compare the volume immediately below the lower lid, the contour alongside the nostril and the change of plane beyond the lip corner. The iris reflection comes from the lighting in both frames. The shader and pigment atlas are unchanged.

For a tighter comparison of two actors at matched exposure, see the [eye study](EYES.md). The window test holds the lighting constant, so it shows how the lids close and reopen. Use the study to check pupil response.

## Direct an actor

The default profile is active for fitted actors through `bindCast`, `castFace`, `newFace` and `castPortrait`. An actor without the anatomical fit keeps the original geometry. Each control is a dimensionless gain from 0 to 1.5. Write a typed constant to check the range during compilation. Keep the same profile across angles of a take.

```nim
import ./adult
const reserved = tissueProfile(cheeks=0.82, lids=0.9)
let listener = newFace(FaceShape(cheekbones:0.32), tissue=reserved)
let control = listener.withTissue(default(TissueProfile))
```

`withTissue` returns a new CastFace and retains the original identity key and follicle bindings. Calling it twice recomputes from the actor's unmodified shape. For a raw performer, bind once with `let layer = role.bindTissue()` and pass `tissue=layer` to `perform` at the same subdivision level. When computing strain, use the same layer for both rest and pose.

## What is measured

Each side has four fitted pairs of raised and recessed regions. Landmark locations, lid span, cheek fullness and the maturity blend come from the original face. A lower-lid contraction loads the pad on that side. Smiling, pressing the lips and inhaling load their own regions. The cast path evaluates the offsets on welded geometry after expression and tissue motion, before splitting out UV islands. The procedural portrait path uses its own fitted vertices. Both recompute normals, keep the pigment coordinates and protect lid and lip contact lines.

The balance uses the normal component of the signed volume derivative on each rest triangle. It is a first-order constraint on rest geometry. Large jaw motion, skull contact and tissue incompressibility would require a separate physical solve. The artist controls shape plausible thickness changes and do not measure tissue depth from a scan.

Run `./sculpt test facial-tissue` for the volume residual, asymmetric contraction, five identities, triangle orientation, blink framing and deterministic replay. Run `./sculpt test portrait-cast` for transfer to the independent procedural topology.
