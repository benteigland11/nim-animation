# Outskirts film studies

[The salon](SALON.md) shows how to cast a haircut, transfer it to another adult and sample its response to wind and head movement.

[Cast a new adult face](AUDITION.md) introduces Mira and Nell and shows how to run the same lighting, blink and smile tests on another character.

[The Long Way](../long_way/README.md) carries one conversation between Corin and Vale through seven locations.

[One More](ONE_MORE.md) uses a three-flash photo booth to compare a posed smile, a flinch and a laugh carried by the face and shoulders.

[Skin under three lights](SKIN.md) compares the fitted skin material on Corin, Tovin and Vale in matched stills.

[Brows, stubble and hairlines](SKIN.md#eyes-brows-and-hairlines) covers fibre gauges, wider framing and the blink check.

[Volumetric cheek motion](CHEEKS.md) compares Corin, Tovin and Vale through a head turn, smile and release with the same tissue solver.

[Vale, Corin and Solt](ENSEMBLE.md) share 34 facial controls, timed gaze shifts and individual skin and hair finishes.

[Act I · Records room](RECORDS.md) covers Corin and Vale at the card catalogue, the articulated grip, and the drawer release.

[Scene 26 · The answer Vale swallows](QUIET.md) covers reusable facial acting, the cast grooms and world-space eyelines.

[Act III · Walking beside Corin](BESIDE.md) covers the paired ridge walk, foot placement, coat construction, and matching cameras.

## Check overlapping expressions

[Expression study](expression_study.nim) holds the camera and light fixed across Tovin, Corin and Vale. From the project root, run

```sh
./sculpt test expressions
work=$(mktemp -d)
nim c -d:release --path:src --nimcache:"$work/cache" -o:"$work/study" examples/outskirts/expression_study.nim
"$work/study" "$work/stills" poses
"$work/study" "$work/motion"
```

Compare the twelve poses per actor. In the 24 fps sequence check the blink during laughter at frame 15, the release of the smile around frames 26–31, full lip pressure at 34 and recovery at 47. The pressure test deliberately requests opening, rounding and smiling together.

Layer the performance first. The engine calls `resolveExpression` automatically when applying the pose. Use it directly to inspect the final weights. Bilabial contact takes priority over aperture, and each blink takes priority over the remaining squint on that side. The checks cover control conflicts and fitted corner motion. Review the rendered performance for intent and timing.

## The outskirts · Act I

Five shots from the Act 1 screenplay, seen from the ridge, the lecture room, and Vale’s desk. The same train that carries the morning commuters cuts across the distant engine test at dusk. This is a silent VFX review edit. It compresses the gaps between scenes and leaves out the actors, dialogue, and score.

| Start | Clip | Frames | Samples × shutter times | Direction |
| --- | --- | ---: | ---: | --- |
| 00:00 | Ridge | 144 | 8 × 2 | The train brakes across the stone arches on the approach to campus. |
| 00:06 | Refusal | 96 | 10 × 4 | Vale circles “absent any means of refusal.” The camera stays too close to see the hand. |
| 00:10 | Release | 120 | 18 × 1 | The morning bulletin cuts to black. A verified group of four identical spikes repeats. |
| 00:15 | Window | 168 | 16 × 1 | The earlier office insert follows the broadcast out to the celebration. |
| 00:22 | Static-fire | 204 | 8 × 2 | An engine lights the clouds for five seconds. Vapor drifts after shutdown. |

## Rebuild the cut

From the source root use Nim 2.4.4, Embree 4, Bash, FFmpeg with libx264, ffprobe, Cairo 2 ABI (`libcairo.so.2`) and Liberation Serif, Sans and Mono. The font environment affects letter spacing and pixel comparisons. The complete 1152 × 480, 24 fps run keeps about 1.14 GiB of raw PPM frames. Use a new directory each time.

```sh
bash examples/outskirts/act1.sh test insert-checks
bash examples/outskirts/act1.sh all first-act
WIDTH=576 SPP=4 SLICES=1 WORKERS=8 bash examples/outskirts/act1.sh burn dusk-draft
first-act/first macro detail 27 28 1152 10 8 4 passes
```

Use `ridge`, `macro`, `signal`, `window` or `burn` in place of `all` for a single shot. The compiled driver takes mode, output directory, first frame, exclusive end, width, samples per shutter time, workers and shutter times. Append `passes` for IDs, depth and the object inventory. The driver also accepts `essay` for a faster direct-lighting preview of the path-traced macro.

## Change a beat

- [ridge.nim](ridge.nim) shares the coaches and viaduct deck in [basin.nim](basin.nim) with Vale’s window. The university, bridge arches, new train details and surrounding grove are procedural. The tower clock and its time are set dressing.
- [essay.nim](essay.nim) uses one path for the nib and wet stroke. Its distance table controls travel speed. The red line stays behind after the pen rises. The quoted clause comes from the script. The surrounding essay prose and the civic bulletin copy are original prop text.
- [letterpress.nim](../../src/sculpt/letterpress.nim) bakes a glyph coverage mask with Cairo. Set the type before launching workers and keep large plates in static storage. The renderer samples the mask in the material so focus, occlusion and camera perspective apply to the type.
- [bulletin.nim](bulletin.nim) sets the cutoff and verification times. The pulse train scrolls behind curved glass with a 3.5 second repeat. The empty interval between groups means fewer than four peaks can be visible mid-scroll.
- [burn.nim](burn.nim) uses the same ignition cue for the exhaust, area around the stand, building reflections and cloud color. The engine’s optional `Atmosphere.puffField` scales both density and emission of the moving vapor, preserving underlying mist. This is a procedural effect with authored motion and sky lighting. It does not simulate combustion.
- For continuity review, the receiver is specific to its close-up. The original wide office shot keeps its lower-detail pen and abstract writing. The close-up uses a separate hero model and readable text. The city still shows recurring façades and the train uses simplified passenger silhouettes.

## Vale’s office

The morning starts close enough to see what Vale was correcting. Focus travels past the window to a celebration that dwarfs the work on his desk. In the coda the cup has been washed and put back, still damp. The camera stays with it.

These are silent environment inserts for scenes 3 and 42 in the Stage 3 blueprint. The morning lead-in precedes Vale picking up the pen and cup. The seven seconds are an editorial choice. The five-second return is in the blueprint. The original pair leaves room for Vale’s reaction, the cut to Corin, and sound.

## Render

Run from the source root with Nim 2.4.4, Embree 4 (`libembree4.so.4` on Linux), Bash and FFmpeg with libx264 and ffprobe. Use a new directory per command. The two video renders retain about 456 MiB of raw PPMs combined.

```sh
bash examples/outskirts/render.sh test checks
bash examples/outskirts/render.sh morning discovery
bash examples/outskirts/render.sh dusk return
bash examples/outskirts/render.sh proof ceramic
```

Both films use 1152 × 480, 24 fps, 16 samples per pixel and a single shutter time per frame. The proof is a 1440 × 600 still at 1024 samples with two bounces and four area lights. Use `WIDTH=576 SPP=4 WORKERS=8` before a film command for a draft. Width must be divisible by 24 for film. The camera uses a 15 mm vertical gate at 2.40:1.

After a film build, get a single frame with object IDs, depth, and a JSON inventory. The end index is exclusive. Set `SCULPT_CODA=1` for the dusk setup.

```sh
SCULPT_CODA=0 discovery/run review 121 122 1152 16 8 passes
```

## Direct the next shot

- [office.nim](office.nim) controls blocking, the focus marks, lighting, and camera. The 41 mm morning lens pulls focus from the desk to 720 m. The 46 mm dusk lens stays close. Both take the engine clock, in ticks at 48 kHz. The first version of these two shots was lost when [window.nim](window.nim) became a portrait. This one is rebuilt from the notes here, so framing and light differ from the earlier clips and from the measurements below.
- [study.nim](study.nim) owns both states of the room. The desktop is at y = 0 and the window is at z = 0. Positions are in metres. The clay speckle and glaze follow the cup’s local coordinates through the flip. The mark in the wood stays in world space. Drafts use abstract pen strokes.
- [basin.nim](basin.nim) builds the city, train, atmosphere, and celebration. Tower construction and launch positions use the same variation seeds. The single volume grid switches from steam to distant plumes once the desk leaves frame. A wider shot showing both would need multiple volumes.
- [canopy.nim](canopy.nim) builds branches and leaves. [proof.nim](proof.nim) isolates the same cleared desk with finite emitters in a tighter composition to judge contact, bounce, clay and glaze. The exterior is omitted in this study.
- [cinema.nim](../../src/sculpt/cinema.nim) supplies thin-lens framing, focus breathing and focus interpolation in reciprocal metres. The studio reserves the center ray for picking on multisample lens shots. The other rays cover equal areas of the pupil. A single sample uses the center ray alone.

## Realism limits

The original motion renders use the studio’s direct lighting with local occlusion and roughness attenuation. The sky and key light are art-directed separately. Glazing filters the primary ray at the window plane using the first hit distance. The filter approximates haze and surface dirt, with no ray-traced interior reflections. Repeating façades, rigid train cars, and leaf silhouettes still read as procedural. The proof is the material target for the next lighting pass. It uses a different camera and light rig, so it cannot measure the lighting contribution alone.

## First light and last light

The [lighting study](light.nim) takes both office compositions intact and replaces their light rigs. The warm edge on the cup, the handle shadow, and the light returning from the desk now come from the geometry and materials. The morning opens with the paper in a shaft of sun. In the return, a broader light spreads across the bare desk. The sun directions, color, apparent size, environment and exposure were directed separately for each shot.

Run from the project root with the office dependencies above and the CPU runtime for [Open Image Denoise 2](https://www.openimagedenoise.org/documentation.html) (`libOpenImageDenoise.so.2`). The engine itself only loads that library when you import `sculpt/denoise`. For the regular lighting checks without OIDN use the first command.

```sh
nim c -r -d:release --path:src -o:/tmp/check-light tests/sculpt/lighting.nim
bash examples/outskirts/light.sh test light-check
bash examples/outskirts/light.sh all relit
WIDTH=576 SPP=8 WORKERS=8 BOUNCES=1 bash examples/outskirts/light.sh coda draft
relit/light morning inspect 121 122 1152 20 12 2 --passes
RAW=1 relit/light coda inspect 60 61 576 36 12 2
relit/light morning inspect 0 1 576 24 12 2 --meter
relit/light coda inspect 0 1 576 24 12 2 --meter
```

Use a fresh directory per script invocation. `all` writes First-light.mp4 (168 frames), Last-light.mp4 (120 frames) and the 12-second Vale-light.mp4. Both use 1152 × 480 at 24 fps with two indirect bounces. Morning uses 20 samples, dusk 36. One sample is reserved for center-ray picking. The frame driver accepts mode, directory, first and exclusive end frame, width, samples, workers and bounces. RAW adds a display-converted copy before denoising. The optional passes include depth, labels and a manifest.

### Light another shot

```nim
import sculpt/cinema

func overcast(p: Point[World], d: Direction[World], t: Tick): Vec3 {.raises: [].} =
  vec3(0.32, 0.38, 0.5) * (0.6 + 0.4*d.rawVec3[1])

proc setDaylight(s: var Exposure) =
  let key = sunlight(worldDirection(-0.4, 0.2, -1), vec3(6, 4, 2), degrees(0.75))
  s.light.illuminate(key, overcast, bounces=2)
```

- The world direction points **toward** the light. RGB gives relative irradiance on a plane facing the source. Angular diameter spans 0.01 to 90 degrees. For half angle a and irradiance E, disc radiance is E / (π sin² a). Tracing a uniform solid-angle sample gives softer shadows at larger diameters while keeping the incident energy fixed.
- Supply scene-linear sky radiance **without** the direct disc. The path tracer samples the disc explicitly at surfaces and adds sky on escape. Include the disc only once. Use `default(Sun)` for skylight alone. The old studio mode remains the default until `illuminate` is called.
- An optional `LinearFinish` receives linear color, albedo and normals integrated over the lens and shutter before bloom and display conversion. The morning shot limits the recorded RGB channels to 19 before denoising. Shadows and reflections use the full light.
- Import `sculpt/meter` to call `shot.meter(frame, settings, ["/stoneware", "/study/desk"], 19)`. This measures the original linear exposure, using center-ray object IDs for the region. Each reading includes luminance percentiles, peak channel and number of pixels at or above the supplied ceiling in any channel. `reading.stopsTo(0.18)` suggests a gain in stops for that median. Hidden subjects have zero pixels. Unknown paths raise an error. A meter pass never adjusts the shot. The example uses 19 as a common diagnostic threshold even though the dusk shot has no cap.

### What to check in the cut

At 576 × 240 and 24 samples on frame zero, the cup median was 0.0528 in the morning and 0.0516 at dusk. The desk median changed from 0.0164 to 0.0326. That keeps the ceramic recognizable while changing the light around it. The desk mask covers different visible areas in these two compositions.

For a noise check, render dusk frame 60 at 576 × 240 with RAW=1, first at 36 samples and then at 384 in another directory. Compared to the undenoised 384-sample frame, RGB root mean square error in 8-bit display values fell from 6.40 to 2.91 after filtering the 36-sample frame on this machine. The reference still has noise. Inspect wood grain and the thin line of light on the glaze in motion. This is a spatial filter without temporal history.

The sky and unseen room are authored radiance fields in relative units. The two apparent sun sizes are artistic choices. Window dirt still filters primary rays only. Steam and rooftop plumes use the existing single-scattering volume. This pass does not model a calibrated atmosphere, glass caustics or a complete room outside the camera.

### Isolate the lighting change

The previous office movies use a different light direction, exposure and sample budget. To see just the contribution of sky and bounced light, run the same traced shot twice with identical exposure, sun, camera and finish. The `--direct` view keeps the backdrop, direct lighting, visible emission and atmosphere but stops at the primary surface. The two images are developed separately, so subtracting their display pixels would not recover a linear light pass.

```sh
relit/light coda direct 36 37 1152 36 12 2 --direct
relit/light coda full 36 37 1152 36 12 2
ffmpeg -i direct/0036.ppm -i full/0036.ppm -filter_complex 'vstack=inputs=2' -frames:v 1 Sun-and-bounce.png
```
