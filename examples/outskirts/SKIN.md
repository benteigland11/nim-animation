# Skin under three lights

[The study](skin_study.nim) holds Corin Dace, Tovin Rell and Edrin Vale at
the same gaze and neutral performance. Each setup uses the same 86 mm lens,
focus distance, exposure, film transform, bounce limit and linear denoiser.
The environment, light positions, source sizes and spectra change together.
The 0.53 degree sun tests relief at the shadow edge. Look at cheek colour
in overcast daylight and the nose and lip highlights in the warm room.

From the project root with Embree and Open Image Denoise 2 installed, run

```sh
nim c -d:release -o:/tmp/skin_study examples/outskirts/skin_study.nim
/tmp/skin_study /tmp/portraits 800 24 12
CONTROL=1 /tmp/skin_study /tmp/original 800 24 12
```

Append names such as `corin vale` for a subset. Each run produces display
PPMs and linear frames. Compare the same basename in each directory.
The control disables only the additional material stage. Random walks can
diverge when the profile changes, so a pixel difference also contains
sampling and denoising variation.

## Author a response

A fitted `bindCast` or `castFace` receives the shared program automatically.
The identity shader supplies its own atlas, scars, expression lines and beard.
The second stage only runs on the face and skips surfaces with zero scattering.
Other meshes, including the eyes, still use their own materials.

```nim
import sculpt/casting

const dry = DermisProfile(pigment:1, vessels:1, relief:1, oil:0.35, depth:1)
skinProgram drySkin, dry
let alternate = actor.withDermis(drySkin)
let original = actor.withDermis(nil)
```

The template checks the four strengths in 0..2 and the relative diffusion
depth in 0.5..1.5 at compile time. Use `naturalDermis` for unit gains or
`applyDermis(point, response, profile)` for runtime parameters. A zero gain
removes that contribution from the second stage. It preserves detail already
in the underlying shader. The studio applies this pass after the identity
shader and before normal validation and light transport.

The static table uses the spectral optics widget at 623, 552 and 460 nm.
At fixed oxygenation the absorption coefficients are affine in melanin and
blood fraction. Interpolate the four corners before computing the transport
length. Apply only the change in absorption from the local reference pigment.
The shallow and deep lobes divide one scattering budget. Fitted masks estimate
the surface layer depth. The random walk uses the actual geometry to find exits.

The pigment estimate from linear red reflectance, the vein and healed spot
patterns and the layer thicknesses are artistic approximations. Set
`SurfaceResponse.melanin` to a positive fraction for an authored base.
The RGB portraits are a look-development comparison, not a measured skin scan.

Run `./sculpt test dermis` and `./sculpt test skin-scatter` for material and
backlit transport tests.

## Eyes, brows and hairlines

Use the same executable for the wider hairline check. This keeps the mark,
lens, aperture and lights fixed and opens up the sensor gate. The overcast
view is useful for judging fine hairs against the background. The hard side
light reveals the transition from the lower lid into the cheek.

```sh
FULL_HEAD=1 LIGHT=overcast /tmp/skin_study /tmp/hairline 700 24 12
LIGHT=sun /tmp/skin_study /tmp/side 800 24 12
nim c -d:release -o:/tmp/lids examples/outskirts/lid_study.nim
for actor in corin tovin vale; do
  /tmp/lids /tmp/eyes 600 12 12 "$actor" 0 18 40 59
done
```

The eye frames show rest, a squint, closure and release. For a material
comparison the `CONTROL` switch disables dermis alone. For a grooming
comparison save frames before changing the engine and render again with
the same settings.

### Specify how a follicle grows

```nim
import sculpt/groom

# Minimum and maximum nominal root diameter (micrometres), tip-to-root
# ratio, fractional variation either side of nominal.
fibreType templeHair, fibreGauge(30, 115, 0.21, 0.25)
var hair = templeHair(0.7, 0.45, 0.3)
```

The constructor takes maturity, a stable unit sample for size and the
pigment ID. An optional fourth value carries exposure along the strand.
Set the strand's points in metres and use a small enough `radiusFloor`
when packing fine tips with `buildCurveMesh`. Runtime tools can use
`strandAt` with a checked `fibreGauge`. The template converts the gauge
at compile time. The cast uses this path for brows, beard, cropped curls,
swept hair and wisps. The existing `BrowStyle` and `stubbleMm` still
control the character design.

Beard roots use the neutral triangle and barycentric weights throughout a
performance. The fitted mouth excludes the lip surfaces. Brows follow the
posed surface by projection, with separate left and right action channels.
The lower lid roll and the broader pad below it share the fitted contour.
The tear strip tapers toward the temple and collapses with the opening.

Run `./sculpt test follicles`, `./sculpt test lid-folds` and
`./sculpt test facial-tissue` for the transfer and contact checks.
