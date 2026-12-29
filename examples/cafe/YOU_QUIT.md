# You Quit · the dry dialogue cut

[You Quit](you_quit_scene.nim) follows the 48 kHz Gemini mix from Tovin clearing his throat to the last look across the table. The three performances share one clock across 24 shots in the original edit and 12 in the [booth cut](YOU_QUIT_CAMERA.md). Vale sees the missing badge before he mentions it. Tovin looks toward the door at 0.72 and 14.10 seconds. We cut to Corin as Tovin finishes talking about the desk, then stay on him through the pause before “disappearing.”

## The story cut

Start in [you_quit_story.nim](you_quit_story.nim) to direct the whole conversation on one [feature screenplay](../film/SCREENPLAY.md). The company supplies a guarded Tovin, a perceptive Corin and a stern Vale. The café supplies the eye marks and camera positions. The script puts performance, dialogue and edit decisions together. All twelve changes of camera follow the recordings.

Watch Corin when Vale says “twice.” Stay with her through “You quit.” The reverse follows the end of “quit” by 0.12 seconds. Tovin has time to look down before he answers. The longer close-up on Tovin comes when he describes the lobby. Stay on his face for Vale’s question about a backup plan. The shot widens for the laugh.

```nim
push onWord("realized"), afterWord("without", offset=0.77), 0.12
```

Both ends of this 12 cm move refer to words in the current phrase. The camera eases to a stop in the gap before “disappearing.” A new alignment moves both endpoints, including at a different frame rate. Use two integer frames for a fixed move. The player rejects reversed or collapsed endpoints, a second push in the same shot and moves across a cut. Run `./sculpt test word-push` and `./sculpt test feature` for retake checks.

For a retake, check the two throat clears, the laughs and the opening glance at the door against the new audio. Those cues use seconds from the start of this mix. The café delivery is fixed at 1,983 frames at 24 fps. The screenplay checks the pauses and minimum shot lengths when it binds the recording.

Use a fresh output folder. The development render below keeps the dressed café and the two walkers. Repeat the same camera and café options when resuming. For a proof of the reveal with the original recording append `461 821` to the render command.

```sh
out=/tmp/you-quit-story
mkdir -p "$out/.work"
cp -r /tmp/you-quit/.work/{voices,timing.json,mix.wav} "$out/.work/"
SCULPT_CAMERA=story SCULPT_CAFE=service SCULPT_GPU="7900 XTX" SCULPT_SPP=4 \
  bash examples/cafe/quit.sh "$out" --pipeline
```

The frozen player can export the edit and a copy of the source with one line number per shot. Use the resulting cuts for a retake. After a full render, build the self-contained player below. Each shot button seeks the continuous movie and opens the matching directions. A smaller MP4 with the same frame count and rate also works. Omit `--movie` for the printable version, which needs a still from each shot.

```sh
work="$out/pipeline/.work"
"$work/play" "$work" edit > "$out/edit.json"
"$work/play" "$work" reading > "$out/reading.json"
python3 -B examples/cafe/tell/reading.py "$out/reading.json" "$work/film" \
  "$out/You-Quit.html" --movie "$out/pipeline/You-Quit.mp4"
```

The viewer groups the source by camera change. For instance, shot 6 starts with `afterLine 0.12` because that cue triggers the reverse. The dialogue that cue refers to is in shot 5. Check both screenplay formats and the movie clock with `python3 -B -m unittest discover -s tests -p test_cafe_reading.py`.

### Scout the café

Use `./sculpt show scout` and `./sculpt show camera-rig`. To compare twelve real renders of the same instant **before** committing to an edit, point the command at a prepared dialogue directory containing `timing.json` and `voices/`. Use a fresh survey directory each time.

```sh
bash examples/cafe/scout.sh /tmp/you-quit/.work 659 /tmp/corin-659 corin
python3 -B examples/sculpt/scout.py /tmp/corin-659 --title 'You Quit' --pick 6
```

The first command builds the current development story with morning service. It uses the discrete 7900 XTX by default, overridable with `SCULPT_GPU`. It writes `survey.jpg`, `survey.json`, the compiled `reading.json` and twelve 864 × 360 frames. The optional actor must be present in the setup. When omitted, the camera uses the scripted subject or a default for that angle. The optional second command marks a selection in mint. Copy its focal length and arc into `frameOn`. The centre lens in column 2 of row 2 (cell 06) repeats the scripted setup. Compare the opening, movement and end before rendering.

For an existing story build, run `"$work/play" "$work" camera-report` for JSON lines covering every frame with `frameOn`. The checker projects the eye mark and estimated crown, tests the eye ray against other actors’ head spheres, and checks screen order and the 180° line against the setup and the prior framed subject. An outgoing focus pull changes that subject. The checks are guides. Inspect the images for hair, shoulders, props and slivers at the frame edges. This model does not ray trace the room for obstruction checks.

### Direct the camera

```nim
frameOn Vale, x=0.74, y=0.36, mm=62, stop=3.2, arc=2
Vale "You're not wearing your badge. And you've checked the door twice since you sat down."
travel onWord("wearing"), afterWord("door"), slide=0.08, rise=0.018
rackFocus Vale, Tovin, onWord("badge"), afterWord("badge", offset=0.58)
```

- Choose an angle with `establish`, `cutTo` or `close`, then put one `frameOn` in its shot. This sets the lens, stop and eye position in fractions from the top left. `follow=0` holds the opening mark. `follow=1` tracks every movement. `Support.tripod` is locked. `support=Support.shoulder` and `support=Support.handheld` add progressively more sway on the scene clock.
- `travel` intervals may overlap. Positive `slide`, `rise` and `advance` move right, up and forward in metres. Positive `arc` orbits to camera right in degrees. `pan` and `tilt` aim right and up in degrees. Use absolute scene seconds or cues in the current phrase. `push` still has one slot per shot and adds to `advance`.
- `rackFocus` uses the live axial eye distances and blends inverse distances. Connect successive pulls through a common actor. Bindings reject collapsed intervals, moves across cuts and overlapping focus pulls. The café player also checks that the angle includes both people.
- To use this in another set, import `sculpt/feature`, bind the opening and current eye marks for each actor, call `cameraAtMark` on `tracks.cameras[i]` and apply the result with `applyCamera`. For surveys, pass compositions from `scoutGrid` variants to `renderGpuSurvey` in `sculpt/finalrender`. It shares the GPU context and isolates temporal history for every candidate.

## Direct the scene

Read [the director’s script](you_quit_film.nim) from top to bottom. This is a separate development reading of the same twelve recordings. It uses the same camera positions as the booth edit. Nine changes of angle follow dialogue. Two stay on frames 969 and 1758.

```nim
  Corin "You quit."
  eyesOn Corin
  silence 1.2
  afterLine 0.65:
    Tovin.looksAway()
    Tovin.plays hurt, 5.2
  play Tovin, clearThroat, 29.60..29.87, 30.02..30.43

  Tovin "This morning. Twenty minutes ago."
```

The eyes turn when Corin starts speaking. Tovin drops his gaze 650 ms after she finishes, during the silence. His reaction lasts 5.2 seconds, through the next line. His throat clear keeps both hand-timed slopes.

### Write a new reading

Use `import sculpt/filmmaking` and declare a `const` scene. The [two-person example](../../tests/sculpt/filmmaking.nim) includes two takes. Run `./sculpt show filmmaking` and `./sculpt test filmmaking`.

- Define a `filmSet` once for the location. Each `coverage` entry gives the actor’s own eye mark, opening gaze and close-up. The default look-away mark here is coffee. The location and daypart in the scene heading label the reading. The player still provides the set, lighting, lens positions and action shapes.
- In `roles`, `natural` inherits the actor profile. `guarded` reduces motion and expression. `perceptive` keeps the body quieter while making facial reactions stronger. `settled`, `antsy` and `stern` select existing temperament presets. The café player applies explicit temperament overrides last. `Tovin.feels nervous, 0.6` adds a state over the current phrase.
- Write `Tovin "…", press` to play an action across the spoken phrase. `continues "…"` keeps the speaker and recording across a cut. `Corin.listens()` lets the speaker finish that recording. `meetEyes Tovin, Vale` directs both eye marks. `eyesOn Corin` directs everyone else toward Corin, including off camera.
- `establish table` opens at zero. `close Tovin` and `cutTo valePair` start on the next spoken phrase. In `onWord "hated":`, the camera and actions respond together to a word in the preceding phrase. Use `onWord "wait", 2:` for a repeated word. Inside the block, `Corin.plays caught, 5.4` gives the reaction a duration in seconds.
- `hold 0.8` requires at least 0.8 seconds in the current shot. `silence 1.2` checks the aligned dialogue for a gap of at least 1.2 seconds from the end of the current phrase, including other voices. Both checks preserve the recorded soundtrack and fail before rendering if the timing is impossible.
- Use `atFrame` for a locked cut and `atSecond` for precisely timed looks, actions or laughs. Inline `look`, `play`, `feel`, `laugh`, `ramp`, `push` and `finish` retain the [screenplay controls](#read-the-scene-in-order). Without an explicit finish, the scene runs through the final recording.

### Render the director’s reading

Use a fresh output folder with the prepared dialogue from an existing preview. Keep `SCULPT_CAMERA=film` on resume. This reading supports the development delivery modes. The original and booth options keep their existing scripts.

```sh
mkdir -p /tmp/you-quit-reading/.work
cp -r /tmp/you-quit/.work/{voices,timing.json,mix.wav} /tmp/you-quit-reading/.work/
SCULPT_CAMERA=film SCULPT_GPU="7900 XT" ROCR_VISIBLE_DEVICES=1 \
  bash examples/cafe/quit.sh /tmp/you-quit-reading --pipeline 1312 1509
```

The range covers the close-up in shot 9 with this alignment. Omit both frame numbers for the whole scene. The frozen player can export the exact source it was built from, the source line for each shot and the resolved cuts. To build the illustrated page after rendering at least one frame from every shot, run

```sh
work=/tmp/you-quit-reading/pipeline/.work
"$work/play" "$work" reading > /tmp/reading.json
python3 -B examples/cafe/tell/reading.py /tmp/reading.json "$work/film" /tmp/You-Quit.html
```

Add `--clip 9 /path/to/Tovin.mp4` to embed a matching shot with sound. The page is self-contained.

### Keep hair readable in motion

For the director's cut on GPU1, start with a prepared dialogue folder.
Use adaptive sampling for a moving proof and uniform sampling as the
reference. The ranges below start on Corin's cut and stop before frame 1248.

```sh
ROCR_VISIBLE_DEVICES=1 SCULPT_GPU="7900 XT" SHOT_JOBS=1 \
  bash examples/cafe/quit.sh /tmp/you-quit --adaptive 1191 1248
ROCR_VISIBLE_DEVICES=1 SCULPT_GPU="7900 XT" SHOT_JOBS=1 \
  bash examples/cafe/quit.sh /tmp/you-quit --detail 1191 1248
```

Repeat with `1312 1409` for Tovin. Omit the range to finish the film.
To test [temporal sampling](../sculpt/AUTHORING.md#temporal-sampling)
against the spatial `--adaptive` reference on the same GPU, use

```sh
ROCR_VISIBLE_DEVICES=1 SCULPT_GPU="7900 XT" SHOT_JOBS=1 \
  bash examples/cafe/quit.sh /tmp/you-quit --uncertainty 1191 1248
ROCR_VISIBLE_DEVICES=1 SCULPT_GPU="7900 XT" SHOT_JOBS=1 \
  bash examples/cafe/quit.sh /tmp/you-quit --uncertainty 1312 1409
```

This development player uses the same portrait focus, edit and 2× sensor.
It freezes a separate `uncertainty/.work` folder. Compare its `film` directory
with `adaptive/.work/film` using the [flicker check](../sculpt/AUTHORING.md#stabilize-background-detail).

The `--detail` and `--adaptive` presets default to `SCULPT_CAMERA=film`, accept `booth`
and `story`, and freeze separate players in `adaptive/.work` and
`detail/.work`. Resume with the same command. Both use Hero's 2× sensor,
cut-aware history and grain-preserving export. For the original lens
behavior at uniform sampling quality, compare with `--hero` and the same camera.

`--adaptive` keeps the full sample count on tiles that detect strands,
partial coverage or geometric edges. Smooth areas cost less. Check the
awning behind Corin and the reflections around the cups for changes in
noise. See [adaptive detail](../sculpt/AUTHORING.md#adaptive-detail-on-the-gpu)
for the engine call and counters.

On one RX 7900 XT the two ranges above gave these results at 2304×960
with four samples per sensor site as the cap. Times sum the 154 logged
frames, including the first frame of each range, excluding build and encode.

| Preset | Corin, 57 frames | Tovin, 97 frames | Total | Colour samples |
| --- | ---: | ---: | ---: | ---: |
| `--detail` | 94.8 s | 139.7 s | 234.5 s | 5.45 billion |
| `--adaptive` | 60.4 s | 71.1 s | 131.5 s | 2.11 billion |

These are the original sampling benchmarks before the lens stability update.
Expect smaller savings when hair or complex geometry occupies more of the frame.

New `--pipeline`, `--hero`, `--detail`, `--adaptive` and `--uncertainty` players include
[lens-aware background stabilization](../sculpt/AUTHORING.md#stabilize-background-detail).
Look for `gpuPipeline/transport-v5` in the film manifest. An older frozen
player keeps its original renderer on resume. Start a separate take to
compare the two, preserving the previous output and dialogue.

On GPU1 (RX 7900 XT) with the v4 lens, the saved `--adaptive` run took
132.49 s for those 154 frames. `--uncertainty` took 129.16 s with 0.12%
more colour samples. Treat this single comparison as similar throughput.
The timing excludes build, replay and encoding. For a repeat, measure
the same regions with the flicker check. Lower midpoint error is better.

| Region | Frame range, inclusive | Crop x y w h | Raw adaptive | Raw uncertainty |
| --- | --- | --- | ---: | ---: |
| Machine | 1312–1408 | `8 315 432 315` | 1.061 | 1.011 |
| Controls during hold | 1312–1331 | `120 517 293 95` | 0.788 | 0.791 |
| Controls during push | 1332–1404 | `120 517 293 95` | 1.544 | 1.369 |
| Awning | 1191–1247 | `5 0 572 435 --translation` | 1.117 | 1.076 |

Check the encoded hold separately. In the 24 fps comparison export, the
controls' error during the hold rose from 0.609 to 0.670 despite the
improvement across the full shot. Also check the cups for softer edges.

On automatic singles the lens holds the opening field of view and allows
for the push and 25 mm of forward movement. It may stop down to cover
the eyes and a plane 120 mm behind them. Backgrounds can become more
legible. Explicit `frameOn` setups, racks and group coverage keep their
authored lenses. Inspect Corin's flyaways at 1237 and the espresso cups
and Tovin's curls through the push at 1332–1404 with this recording.
See `./sculpt show portrait-focus` for the reusable engine control.

### Full-depth geometry splits

GPU transport v5 chooses splits by surface area throughout the BVH.
The previous builder used that cost at the root and midpoint splits
below it. The GPU still refits the chosen tree across poses. Use a fresh
output with `--uncertainty` for the ranges above and `1758 1770` for the
three-person wide shot. Confirm `gpuPipeline/transport-v5` in the manifest.

These [per-frame measurements](../../evidence/cafe-sah.csv) use GPU1
(RX 7900 XT), the film camera, 2304×960 delivery and the same 2× sensor.
Times sum logged frames including the opening build, excluding player
compilation and encoding. The close-up comparison uses saved v4 timings.
Both wide runs were rendered back to back. Workstation load varied.

| Frames, inclusive | v4 total | v5 total | v4 GPU trace | v5 GPU trace |
| --- | ---: | ---: | ---: | ---: |
| Corin 1191–1247 | 58.89 s | 50.55 s | 48.72 s | 34.75 s |
| Tovin 1312–1408 | 70.27 s | 55.45 s | 58.12 s | 42.08 s |
| Table 1758–1769 | 15.98 s | 13.27 s | 10.16 s | 7.33 s |

The first BVH build cost about 0.9–1.0 s extra per shot. Expect less
benefit for stills and frequent topology changes. The two close-ups
used 0.0012% more colour samples. Their RGB difference was 0.30 RMS in
8-bit units. The CSV gives per-frame RMS, peak channel difference and
the percentage of pixels with any channel differing by more than four.

For motion checks, use v4 as the registration reference. In the raw
frames the controls held at 0.791 during the stationary opening and
changed from 1.245 to 1.283 across Tovin’s shot. The largest individual
differences in the wide shot were at the base of the water glass.
Check `--rect 1282 796 139 120` where midpoint error rose from 1.970
to 2.047 over the twelve frames.

### Hardware ray queries

**Fused Vulkan tracing is the default for a prepared café folder.**
With the [Vulkan dependencies](../sculpt/AUTHORING.md#vulkan-ray-queries)
installed, use the parent folder for the full edit, or add `--gpu FIRST PAST`
for a proof. Both use the film camera, portrait focus, temporal sampling,
HIP and one shot at a time. On this workstation, select GPU1 with the
environment variables below.

```sh
export ROCR_VISIBLE_DEVICES=1 SCULPT_GPU="7900 XT"
bash examples/cafe/quit.sh /tmp/you-quit --gpu 1191 1193
bash examples/cafe/quit.sh /tmp/you-quit
```

The second command renders or resumes the whole edit and encodes it.
Use `ray-query/.work/film/final.json` to check the result. Explicit
`--ray-query` uses the same snapshot. If `gpu/.work/play` already exists,
`--gpu` resumes that older hybrid preview with its original settings.
Use `--ray-query` or omit the mode for fused delivery in that case.
`--gpu-preview` creates a separate hybrid preview in `gpu-preview/.work`.
The explicit `--uncertainty` comparison keeps its OpenGL backend.

```sh
ROCR_VISIBLE_DEVICES=1 SCULPT_GPU="7900 XT" SHOT_JOBS=1 \
  bash examples/cafe/quit.sh /tmp/you-quit --ray-query 1191 1248
```

Repeat with `1312 1409` and `1758 1782`. The ranges exclude the last
argument. Confirm `gpuPipeline/ray-query-v2`, `temporal-uncertainty-v1`
and the 4608×1920 sensor in `film/final.json` for 2304×960 output.
Use a new prepared folder for v2. Frozen players keep their original version.

#### Split ray experiment

Keep `--ray-query` for café delivery. For a diagnostic run, substitute
`--wavefront` in the commands above. It freezes a separate player in
`wavefront/.work` and records `gpuPipeline/wavefront-v1`. The two modes
share the same tile budget, lens, random stream and material programs.
See the [pass definitions](../sculpt/AUTHORING.md#vulkan-ray-queries).

The [paired frame measurements](../../evidence/cafe-wavefront.csv) cover
the same 178 film frames on GPU1, one RX 7900 XT, with 12 workers and one
shot at a time. Times sum frame logs, including startup and writing PPMs.
Player compilation and video encoding are separate. GPU tracing includes
classification and shading, excluding acceleration builds and denoising.

| Run | Fused render | Split render | Fused GPU trace | Split GPU trace |
| --- | ---: | ---: | ---: | ---: |
| 1, split without per-pass timers | 64.022 s | 81.437 s | 38.819 s | 46.881 s |
| 2, reversed order with timers | 65.250 s | 79.123 s | 39.132 s | 47.470 s |
| 3, paired shader cache | 72.287 s | 77.110 s | 39.117 s | 47.539 s |

In run 1, split ran first for the table and Tovin, second for Corin.
Eight split stages compiled on demand. Run 2 reversed each pair. One
stage on each side needed recompilation because two shaders mapped to
the same cache slot. Run 3 repeated that order after adding a second
cache location per key. All 24 stages hit the cache across the six
processes after priming. The driver still creates Vulkan pipelines.
Host activity varied across runs, especially on the table shot.

Within each pair, all 178 delivered PPMs matched byte for byte, with
identical tile counts, sample totals and temporal decisions. The CSV
records the common SHA-256 of each pair. Runs 1 and 2 also matched the
earlier reference renders. The scene source changed between builds, so
compare run 3 against its own control. I rebuilt the earlier renderer with the
same scene snapshot. All 178 frames matched that control too.

In run 3, the split passes took 2.746 s for lens intersections,
10.836 s for first-hit lighting and scattering and 33.076 s for the
remaining paths and sample resolve. The 4608×1920 sensor has 35 bands
of up to seven workgroup rows. Four sample rounds and three passes per
round mean 420 shading dispatches instead of 35. The split path reuses
31.5 MiB of lane storage across bands. Inactive lanes still enter each
dispatch and check their budget. The aggregate trace cost rose even
without the extra timestamps in run 1. The timings do not isolate the
cost of barriers from memory traffic and shader execution.

#### Compact secondary rays

Use `--compact-rays` in place of `--ray-query` for the experimental
`gpuPipeline/wavefront-v2` player. Its snapshot lives under
`compact-rays/.work`. Keep `--ray-query` for delivery.

The [three-way GPU1 comparison](../../evidence/cafe-compact-rays.csv)
replays one frozen film scene on one RX 7900 XT. Each player uses
12 workers, the 4608×1920 sensor, a four-sample cap, temporal sampling,
HIP denoising and 2304×960 output. Run each range in a fresh process
after warming the shader cache. Run the table in fused, split, compact
order. Rotate the first player to the end for each subsequent range.
Totals include startup and PPM writing, excluding building the player
and video encoding. GPU time below covers classification and tracing.

| Frames | Fused total | Split total | Compact total | Fused GPU | Split GPU | Compact GPU |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Table 1758–1781 | 12.515 s | 13.863 s | 14.281 s | 6.397 s | 7.789 s | 7.968 s |
| Corin 1191–1247 | 24.003 s | 27.444 s | 27.446 s | 15.539 s | 18.789 s | 19.201 s |
| Tovin 1312–1408 | 27.278 s | 30.697 s | 31.623 s | 16.982 s | 20.640 s | 20.971 s |
| All 178 | 63.796 s | 72.004 s | 73.350 s | 38.918 s | 47.219 s | 48.140 s |

Each player matched every reference PPM byte for byte. Sample tiers,
colour counts and temporal decisions matched too. The CSV records a
shared SHA-256 per frame. The compact pass queued 2,244,700,709 of
2,431,792,544 colour samples (92.3%). That took 70,152,410
groups of 32 lanes. The original split path launched four rounds across
the whole sensor, then returned early on samples beyond the tile budget.
The compact path launched 64.4% fewer continuation lanes.
Its continuation time was 33.621 s against
32.861 s for split. Most live samples still needed
a bounce or another camera layer, and the compact pass added queue writes
and indirect lookups. These measurements cover this scene and device.

#### Shader cache and denoising

New Vulkan builds use the [shader cache and HIP memory policy](../sculpt/AUTHORING.md#shader-cache-and-denoising)
automatically. The [per-frame results](../../evidence/cafe-shader-cache.csv)
compare two passes over the same 178 frames on GPU1, one RX 7900 XT.
Each range ran in a separate process with 12 workers, the v2 film camera,
4608×1920 sensor, temporal sampling and 2304×960 delivery. The control
used the same executable with `SCULPT_SHADER_CACHE=off` and
`SCULPT_HIP_MEMORY=default`. Leave driver caching alone for both.

| Measured time | Control 1 | Partly cached | Control 2 | Fully cached |
| --- | ---: | ---: | ---: | ---: |
| Corin 1191–1247 | 26.323 s | 24.127 s | 24.983 s | 23.742 s |
| Tovin 1312–1408 | 27.928 s | 27.405 s | 27.933 s | 26.914 s |
| Table 1758–1781 | 14.421 s | 13.199 s | 13.470 s | 12.291 s |
| **All frames** | **68.672 s** | **64.731 s** | **66.386 s** | **62.947 s** |
| Shader setup within total | 3.167 s | 1.814 s | 3.022 s | 0.014 s |
| HIP denoising within total | 10.215 s | 9.641 s | 10.301 s | 9.904 s |

The partly cached run started with Corin's shaders from a short probe.
Five of nine stages hit the disk cache. It ran first on the table and
Tovin, second on Corin. The next pass reversed the order for each range
and reused all nine stages. A separate six-frame Corin probe measured
1,165 ms for setup with an empty cache and 2.2 ms on reuse. Totals sum
logged frames including startup and the last write, excluding the Nim
build and encoding. Workstation load affects elapsed time, particularly
the first frame. Expect the cache to help most on repeated short shots.

OIDN 2.5.1 reported high-quality HDR filtering with both guides in both
configurations. The default used two overlapping 2400×1920 tiles and
1.33 GB. With sufficient VRAM the larger budget used one 4608×1920 tile
and 2.55 GB. All four runs matched each other and the previous player
byte for byte. Sample tiers and temporal decisions matched on every
frame, with 2,431,910,016 colour samples per run. The CSV records the
common PPM SHA-256 for each frame.

#### Ray tracing profile

Fresh Vulkan builds enable shaderc performance optimization on the
SPIR-V generated from Sculpt shaders. No new scene flags are needed.
The [GPU1 benchmark](../../evidence/cafe-ray-profile.csv) compares a
frozen v2 player with packed frame export against the optimized build
using the same film camera, 2× sensor and temporal sampling. Both ran
serially on one RX 7900 XT with 12 workers. The optimized player ran
first for the table and Tovin, second for Corin.

| Frames, inclusive | Original render | Optimized render | Original GPU trace | Optimized GPU trace |
| --- | ---: | ---: | ---: | ---: |
| Corin 1191–1247 | 28.789 s | 26.257 s | 20.028 s | 15.531 s |
| Tovin 1312–1408 | 32.305 s | 28.024 s | 22.045 s | 16.928 s |
| Table 1758–1781 | 15.907 s | 14.049 s | 9.013 s | 6.404 s |
| All 178 frames | 77.001 s | 68.330 s | 51.086 s | 38.863 s |

All PPMs matched byte for byte. Each frame had identical sample tiers,
colour sample counts and temporal budget decisions. The CSV includes
the shared SHA-256 of each pair. Totals sum frame logs including startup,
runtime shader compilation and final writes. Building the player and
encoding video are separate. The three first frames together took
6.977 s originally and 10.488 s optimized. Short shots can lose time.

In a separate Corin probe, the RADV shading disassembly contained 796
scratch loads and 476 scratch stores before optimization, 39 of each
afterwards. These are static instruction counts on this driver. The
timed run used ordinary driver settings. Across the optimized run,
`rayClassifyMs` accounted for 0.845 s and `rayShadeMs` for 38.018 s
of the GPU trace. Acceleration builds and HIP denoising are separate.
See [profiling the Vulkan passes](../sculpt/AUTHORING.md#vulkan-ray-queries).

#### Packed frame export

New GPU pipeline players automatically convert the graded image to PPM
bytes before readback. See [frame export](../sculpt/AUTHORING.md#keep-denoising-and-film-on-the-gpu)
for the opt-in flag on individual exposures. Existing frozen players retain
their writer. The tracer, sample budget and file format are unchanged.

The [paired GPU1 timings](../../evidence/cafe-packed-film.csv) cover the
three ranges above with one RX 7900 XT, 12 workers and the v2 tracer.
Each pass rendered the table, Corin and Tovin in sequence. The packed
player went first on the table and Tovin in pass one. Pass two reversed
player order for each shot. All 178 PPMs matched byte for byte in each
pass, with identical colour sample counts. Totals include the first
frame and final write of each range, excluding compilation and encoding.

| Range | Original | Packed | Original, reversed | Packed, reversed |
| --- | ---: | ---: | ---: | ---: |
| Corin 1191–1247 | 29.484 s | 28.745 s | 47.175 s | 29.716 s |
| Tovin 1312–1408 | 33.847 s | 32.378 s | 44.544 s | 34.604 s |
| Table 1758–1781 | 16.150 s | 19.988 s | 20.578 s | 16.175 s |
| Total | 79.481 s | 81.111 s | 112.297 s | 80.495 s |

Workstation load varied. Frame 1758 alone took 6.703 s packed versus
3.381 s original in pass one. Use the stage timings to estimate savings
on another machine. Pooling both passes and excluding each range’s first
and last frames, median readback fell from 17.39 to 3.31 ms and median
GPU execution stayed near 238 ms. Pixel transfers fell from 24 to 3
bytes per output pixel. CPU preparation and file writing overlap GPU
execution, so their savings do not add directly to the frame savings.

The CPU writer uses the same compile-time sRGB thresholds. On a seeded
2304×960 float image, ten alternating writes per version after warm-up
gave median times of 103.1 and 21.2 ms with identical files.

#### GPU character deformation study

Use `--gpu-deform` to try bound stubble on the GPU. This development
mode inherits the film lens, adaptive sensor and temporal uncertainty
settings from `--ray-query`. It writes to `gpu-deform/.work`. Check for
`gpuPipeline/ray-query-v3` and a positive `residentStrands` count on a
bearded actor. Continue using `--ray-query` for the established v2 path.

```sh
ROCR_VISIBLE_DEVICES=1 SCULPT_GPU="7900 XT" SHOT_JOBS=1 \
  bash examples/cafe/quit.sh /tmp/you-quit --gpu-deform 1758 1782
```

The [paired GPU1 timings](../../evidence/cafe-deformation.csv) compare the
frozen v2 player with the deformation study, including the CPU face
and coat caches. Each pair ran serially on one RX 7900 XT with 12 workers.
For the first pass, v3 ran first on Tovin and the table, v2 first on
Corin. The second pass reversed both shot and player order. Times sum
logged frames, including each cold start and final write, excluding build
and encode. The host was shared and its load varied. Read the two pairs
together. The comparison measures the whole change, including CPU work.

| Frames | v2 first pass | v3 first pass | v2 second pass | v3 second pass | Combined time change |
| --- | ---: | ---: | ---: | ---: | ---: |
| Corin 1191–1247 | 31.51 s | 33.40 s | 29.93 s | 32.34 s | +7.0% |
| Tovin 1312–1408 | 33.59 s | 36.74 s | 36.35 s | 35.51 s | +3.3% |
| Table 1758–1781 | 19.46 s | 16.47 s | 16.55 s | 16.83 s | −7.5% |
| All 178 | 84.56 s | 86.62 s | 82.82 s | 84.67 s | +2.3% |

Geometry uploads fell from 1.410 GB to 1.160 GB per pass. The table
shot bound 49,766 strands and reduced summed host work by 27%. Host work
overlaps GPU tracing, which changed by 0.05% across all frames.
The first pass differed by 0.30 RMS on an 8-bit scale. At least one
channel changed by more than four levels in 0.104% of pixels, with
a peak difference of 126. Inspect isolated highlights, moving whiskers
and the encoded edit before picking a mode. Raw median midpoint error
on the espresso machine went from 1.015 to 1.008 and on the controls
from 1.260 to 1.278. Use the rectangles below to repeat these checks.

The largest channel differences occurred in foliage at frame 1210,
a bottle behind Tovin at 1340 and the water glass at 1780. The two
passes produced identical raw frames within each version. Replacing
the initial hand-written shader math with the Nim-generated procedure
also reproduced all 178 v3 frames byte for byte. The timing columns
cover the initial implementation. A separate smoke test of the final
café commands at 1758–1760 reproduced those v3 frames. A fresh v2
build differed from the frozen reference by up to seven 8-bit levels
in that check. The v2–v3 differences therefore include build changes
beyond strand placement.

#### Shared buffers and tile scheduling

The [178-frame GPU1 comparison](../../evidence/cafe-ray-queue.csv)
uses the RX 7900 XT, 12 workers, one render job and the same film camera.
For each range the v2 player ran immediately before the frozen v1 player.
Totals sum the frame log, including the first build and final write.
Player compilation and encoding are separate. GPU trace includes the
new classification pass. A single pair cannot resolve very small gains.

| Frames, inclusive | v1 total | v2 total | v1 GPU trace | v2 GPU trace |
| --- | ---: | ---: | ---: | ---: |
| Corin 1191–1247 | 31.08 s | 29.58 s | 21.74 s | 20.24 s |
| Tovin 1312–1408 | 35.36 s | 33.36 s | 23.71 s | 21.74 s |
| Table 1758–1781 | 15.70 s | 15.68 s | 9.37 s | 9.14 s |
| All 178 frames | 82.13 s | 78.61 s | 54.82 s | 51.13 s |

On the wide shot, median v2 host work after startup took 396 ms and
tracing took 381 ms. The two overlap. Check both before attributing
elapsed time to the GPU. Startup took longer in v2 for all three shots.
The new path used 0.037% fewer colour samples. The images differed by
0.33 RMS on an 8-bit scale. The peak channel difference was 132 and
0.118% of pixels differed by more than four levels in any channel.

Use `benchmarks/photoreal/flicker.py` with v1 as the registration reference.
Over 1312–1408 the raw median midpoint error on the espresso machine
(`--rect 8 315 432 315`) changed from 1.006 to 1.010. On the controls
(`--rect 120 517 293 95`) it changed from 1.265 to 1.259. In matching
178-frame H.264 encodes (CRF 10, slow, grain), the same errors rose
from 1.012 to 1.029 and 1.265 to 1.287. The wall and cups improved
slightly. Inspect the encoded edit separately before delivery.

#### Original Vulkan comparison

These [v1 GPU1 frame timings](../../evidence/cafe-ray-query.csv) include
the opening frame and exclude player compilation and encoding. The first
three comparisons use saved OpenGL v5 runs. The last pair ran back to
back on the same RX 7900 XT and repeats the first twelve wide frames.

| Frames, inclusive | GL total | Vulkan total | GL trace | Vulkan trace |
| --- | ---: | ---: | ---: | ---: |
| Corin 1191–1247 | 50.55 s | 37.37 s | 34.75 s | 21.41 s |
| Tovin 1312–1408 | 55.45 s | 42.92 s | 42.08 s | 23.32 s |
| Table 1758–1769 | 13.27 s | 14.26 s | 7.33 s | 4.62 s |
| Table 1758–1781 | 22.41 s | 15.72 s | 14.56 s | 9.28 s |

The two Vulkan wide runs produced identical raw pixels over their
shared range. Their first frames took 6.40 s and 2.80 s. After startup
the 24-frame run took a median 558 ms per frame against 769 ms on GL.
The second frame rebuilt 35 of 40 groups. A group with even one moving
piece needs a rebuild.

Across the 154 close-up frames Vulkan used 0.009% fewer colour samples.
RGB differences from v5 averaged 0.39 RMS on an 8-bit scale, with isolated
channel differences up to 113. The CSV records the fraction of pixels
over four levels as a percentage. With v5 as the registration reference,
the espresso machine's raw midpoint error moved from 1.012 to 1.007
across Tovin’s shot. The encoded opening hold rose from 0.664 to 0.701.
Use the same crop and codec for comparisons. The speedup does not
guarantee lower flicker.

### Keep the eyes readable

Fresh `film` and `story` players call `result.eyeLight()` once per composition after positioning the camera. The same light serves every actor with projected `softFilm` eyes. For another development shot, import `sculpt/development` and call it after setting up your camera and lighting. A second call replaces the first. For example, to shift the reflection to camera right, use

```nim
result.eyeLight(across=metres(0.09), rise=metres(0.04))
```

The light travels with the camera. It reflects in the cornea without filling the face or changing the pupil meter. The renderer approximates the source as a disc and tests visibility toward its centre through lids, lashes and glasses. Increase `radius` to spread the reflection or lower the linear RGB `intensity` to soften it. Omit the call to use set lighting alone. The denoiser receives the reflection edge separately from the underlying pigment.

Use the range `830 1509` with the film command above to check the glasses, the reverse, Corin's reaction and Tovin's camera push. For stills with this alignment, compare frames 856, 1191 and 1404. Check a blink in motion. The highlight should vanish behind the lid. Use a new output folder when changing the rig. Run `./sculpt test eye-light` for the isolated shadow and transmission checks.

### Check the cheeks and skin in close-up

Rebuild the development player and use a fresh output folder. Fitted actors with
`naturalTissue` and `photographicSkin` pick up this treatment automatically.
The cheek shape and optical thickness share the actor's fitted landmarks.
The CPU and resident GPU evaluate the same Nim function for fine pores and
vertical lip grooves. The GPU keeps the resting coordinates in its skin cache
and filters this detail at each primary hit as the camera moves. Production
keeps its previous skin treatment.

Compare Vale through glass at frame 856, Corin at 1191 and Tovin turning into
the light at 1404. Use the film range `1191 1509` to check that the texture
stays put through the reverse and push. Keep exposure, eye light, sample count
and denoiser fixed between builds. For a geometry control use
`actor.withTissue(tissueProfile(cheeks=0))`. To isolate the identity shader
use `actor.withDermis(nil)`, which removes the entire dermis pass.

Run `./sculpt test facial-tissue` for cheek balance and protected contacts,
`./sculpt test epidermis` for filtering and motion, and
`bash tests/sculpt/check.sh --gpu "7900 XT" --hip` for device parity.

## Read the scene in order

Start in [you_quit_scene.nim](you_quit_scene.nim). Follow the 12 `shot` blocks from top to bottom. Each contains the words, looks and reactions for that part of the scene. [you_quit.nim](you_quit.nim) handles the room, cameras, character rigs, recorded voices and rendering. The original 24-shot edit and the short gaze study use the same performance with their own coverage.

For a first pass, write dialogue and give the actors intentions. This alternate reading of Tovin's monologue uses the same recording. It cuts to Corin on “hated” and stays with her until Tovin starts the next thought. The camera push keeps its exact frame numbers.

```nim
  shot pastVale:
    Tovin "Nothing happened! That's the whole problem!"
    play Tovin, press
    hearOut Corin
    hearOut Vale
    look Corin, atTovin
    look Tovin, atVale
    look Tovin, atCorin, onWord("problem") - 0.08

    continueLine Tovin, "I'm thirty-eight, Vale."
    feel Tovin, Emotion.nervous, 0.6
    look Tovin, atVale, onWord("thirty")
    continueLine Tovin, "I spent six years sitting at a desk I hated because it looked sensible on paper."
    look Tovin, coffee, onWord("years")

  shot onWord("hated"), onCorin:
    play Corin, caught, onWord("desk")..afterLine(2.0)
    look Corin, coffee, onWord("sensible")
    look Corin, atTovin, afterLine(1.0)

  shot onTovin:
    continueLine Tovin, "I woke up today and realized I couldn't walk through that lobby one more time without"
    push 1332, 1404, 0.12
    look Tovin, atVale
    look Tovin, coffee, onWord("without")
    continueLine Tovin, "disappearing."
    play Tovin, hurt, onLine(-0.6)..afterLine(2.0)
    look Vale, coffee, afterLine(0.4)
```

### How speech sets the clock

Use `import sculpt/screenplay` and declare a `const` with `recordedScene(Seat, Mark, Angle, Action)`. Import `sculpt/actorplan` for `Emotion`. Declare each actor and their opening eye mark before the first shot. The [short example](../../tests/sculpt/screenplay.nim) plays two different takes of the same exchange.

- `Tovin "..."` and `say Tovin, "..."` start a recording. `continueLine` keeps that recording and starts a new phrase. A camera cut alone leaves the current phrase in scope. `hearOut` applies to the whole recording.
- `look` without a time starts on the first spoken word of the current phrase. A bare `play` or `feel Tovin, Emotion.nervous, 0.6` builds and releases over that phrase, including any pauses inside it. A listener can use the same timing as the speaker. The development booth player layers these emotions on the cast profiles.
- `onLine()` and `afterLine()` refer to the first word's onset and the last word's release in this phrase. `onWord("problem") - 0.08` anticipates the word by 80 ms. `afterWord("today") + 0.5` waits half a second. For repeated words use `onWord("I", occurrence=2)`. The English alignment keeps apostrophes and splits hyphens, so “thirty-eight” has two cues.
- The opening shot starts at frame zero. Later `shot onTovin` blocks open on the first dialogue or continuation inside them. `shot onWord("hated"), onCorin` uses the preceding phrase. Automatic cuts round to the nearest frame. `finish()` rounds up to include the last recording's tail.
- To lock an edit, use `shot 969, pastVale`, `push 1332, 1404, 0.12` (metres) or `finish 1983` (exclusive). Actor times in numbers are absolute scene seconds. `play Tovin, press, 40.90..42.80, 44.10..45.70` specifies the rise and release. One range uses default slopes. Either form accepts word cues and an optional final weight. `ramp` holds a change. `laugh` takes onset, duration and strength.
- For an exact emotional arc, use `feel Tovin, feeling(Emotion.nervous, 0.8).during(40.5, 41.2, 44, 45.5)`. An unbounded `feeling(...)` applies to the whole scene.

Bind once with `let booth = boothScript.perform(recordings, fps=24)`. Each `RecordedLine` carries role, text, start and duration in 48 kHz samples (`samples`), plus the local `WordWindow` values used by `fitWords`. The café player reads these from `timing.json`. Changing dialogue needs a matching recording and alignment. A new take can move relative cues. Locked cuts, pushes and absolute seconds stay fixed. The player rejects colliding cuts, overlapping looks, or a push that crosses a cut.

Run `nim check examples/cafe/you_quit_scene.nim` to check the cast and word references without recordings. Run `./sculpt test screenplay` to exercise timing. The original `screenplay` macro still works for fixed scenes without word alignment.

## Rebuild

Use the café toolchain described in [the set notes](README.md) with Python 3.10+, NumPy, soundfile, SciPy, OpenCV, Pillow, eSpeak NG, FFmpeg, Embree and Open Image Denoise. The source directory is the original Gemini export containing `youQuitGemini_dialogue.wav`, `youQuitGemini_mix_report.json`, `youQuitGemini_aligned.json` and the mono WAVs in `lines/`. Use a separate output directory for each edit.

```sh
bash examples/cafe/quit.sh /tmp/you-quit /path/to/voice_you_quit_gemini
bash examples/cafe/quit.sh /tmp/you-quit --resume
bash examples/cafe/quit.sh /tmp/you-quit --cut
```

The first command prepares, builds, renders, encodes and verifies. The second resumes interrupted frames with unchanged inputs. The third encodes and verifies existing frames. Set `WORKERS` to adjust render concurrency. The finished film is 1,983 frames at 24 fps, 1152 × 480, with a stereo soundtrack and a separate SRT. The master gets 550 silent samples at the tail to fill the final frame. There is no added music, reverb or room layer.

## The booth cut

Set `SCULPT_CAMERA=booth` for the [12-shot camera plan](YOU_QUIT_CAMERA.md). Eleven shots are locked. Only Tovin’s confession moves. The default is `original`. Each snapshot freezes the edit, so repeat the setting when resuming. To reuse the existing performance, copy just the dialogue inputs from a prepared take into a fresh folder.

### Character profiles and scene emotions

The development booth cut imports [shared cast profiles](../outskirts/profiles.nim). Define each character once with `actorProfile(identity, temperament, mobility=1, expressivity=1)`. The two gains range from 0 to 1.25. They control spontaneous motion and upper-face expression. The current three profiles preserve the established settled take and individual identity seeds.

Use `sculpt/development` and pass the profile to `dialoguePlan`. The scene owns feelings and director notes. Reusing the profile in a later scene starts clean.

```nim
# In the cast module
let pilot = actorProfile(tovinRell.role.identityKey, Temperament.stern, mobility=0.85)

# In a scene using the same cast
const tension = feeling(Emotion.nervous, 0.8).during(40.5, 41.2, 44.0, 45.5)
const release = feeling(Emotion.relieved, 0.6).during(44.0, 45.5, 47.0, 49.0)
let plan = dialoguePlan(middle, pilot, lines, states=[tension, release])
```

Use `feeling` alone for a whole scene. Its optional intensity is between zero and one. The four times in `during` are onset, peak, last hold and return to baseline in absolute scene seconds. A `const` declaration catches invalid timing at compile time. Overlapping states share a total strength of one at most. Repeated cues for the same emotion use the strongest active value. The same clock runs across cuts and while listening. `withTemperament` lets a director audition a copy of the profile.

| Temperament | Speech and listening |
| --- | --- |
| `settled` | Let the brows anticipate a stress and save shifts of weight for strong local peaks. |
| `antsy` | React sooner, widen the eyes briefly and move on more secondary stresses. |
| `stern` | Hold still longer, knit the brows through the phrase and lean into a strong stress. |

For the café runner, `SCULPT_<ACTOR>_MOOD` optionally overrides the base temperament for a take. It defaults to `profile`. Set `SCULPT_<ACTOR>_STATE` independently to `neutral` (default), `nervous`, `angry`, `sad` or `relieved`. The runner applies these states to the entire scene. Use a fresh output for a changed performance and repeat settings when resuming.

```sh
export SCULPT_TOVIN_MOOD=stern SCULPT_TOVIN_STATE=nervous
export SCULPT_CORIN_STATE=sad SCULPT_VALE_STATE=relieved
```

Presets apply to development booth renders from `--native` through the GPU modes. The original camera cut and production channel retain their previous acting. Use `directAccent` to specify a gesture, `skipAccent` to omit one or `hearOut` to avoid an interruption. The script, mouth timing and eye marks stay on the original clock. Compare the shoulders in the opening wide shot and the brows around frames 991–1046.

```sh
mkdir -p /tmp/you-quit-booth/.work
cp -r /tmp/you-quit/.work/{voices,timing.json,mix.wav} /tmp/you-quit-booth/.work/
export SCULPT_CAMERA=booth SCULPT_GPU="7900 XTX" SCULPT_SPP=4 SHOT_JOBS=1
bash examples/cafe/quit.sh /tmp/you-quit-booth --pipeline 1293 1299
bash examples/cafe/quit.sh /tmp/you-quit-booth --hero 1293 1299
```

Compare both sets of frames at the cut to Tovin. Omit the range to render the whole edit in the chosen mode. To inspect a single pose far from a cut without replaying earlier frames, use the frozen GPU player with the same GPU environment and OIDN library path as the runner.

```sh
work=/tmp/you-quit-booth/pipeline/.work
LD_LIBRARY_PATH="$PWD/build/oidn-2.5.1.x86_64.linux/lib:${LD_LIBRARY_PATH:-}" \
  SCULPT_PIPELINE=1 SCULPT_HIP=1 SCULPT_RESIDENT=1 "$work/play" "$work" gpu-still 12 1404 1405
```

The still goes to `stills/1404.ppm` without temporal history. Use a fresh folder for revised marks. The movie uses only the continuous frames in `film/`.

### Morning service

Use `SCULPT_CAFE=service` on the development booth cut for the [alternate lights](counter.nim) and [background actors](service.nim). The default is `daylight`. Start a new output and repeat the café setting on resume. The existing camera plan, dialogue and acting controls work with either set. This example renders the first 21 seconds as frames using the prepared mix.

```sh
out=/tmp/you-quit-service
mkdir -p "$out/.work"
cp -r /tmp/you-quit/.work/{voices,timing.json,mix.wav} "$out/.work/"
SCULPT_CAFE=service SCULPT_CAMERA=booth SCULPT_GPU="7900 XTX" SCULPT_SPP=4 SHOT_JOBS=1 \
  bash examples/cafe/quit.sh "$out" --pipeline 0 504
```

The `openingTime` lighting setup uses cooler window fill, a warm edge on the seated cast and less light in the service alcove. Two black flags screen the aisle from the sun and overhead light. Compare the faces at 20, 105 and 188 with the same exposure across the cut. Use the empty-room command below with this build to inspect the light without any actors.

Linn crosses behind the booth in the opening wide shot. Oren passes the storefront during Corin’s first reverse. Their timing comes from the 48 kHz dialogue clock. To move the crossing, change the time at which the actor reaches the floor mark in `crossAt`. Heading zero points along +Z. A positive quarter turn points along +X. The speed is in metres per second. Check both edges of the frame before culling a walk, including shadows and reflections. The rest of the exchange stays quiet.

For a new extra, compare the [cast](service.nim) with the leads from the front and in profile under the same light. Use `./sculpt show new-person` and the [proportion study](../outskirts/AUDITION.md#separate-identity-from-styling) to change the underlying head. Linn’s narrow jaw and projecting bridge read in profile at frame 20. Oren’s wide cheeks carry through the soft window focus at frame 233. Check the shot again with the camera focused on the speaker.

`walkPast` uses the walking rig to drive head, shoulders, coat and sleeves. It draws only the upper body. Keep wrists and waist hidden throughout the shot. For a clear view of the feet or hands, use `./sculpt show walk-suit`. For other screened crossings start with `./sculpt show walk-past`.

### Check the empty room

Set `SCULPT_EMPTY=1` on a `gpu-still` command. The player resolves the original eye marks and focus, then rebuilds only the room. This writes `empty/` separately from `stills/` and has no effect on a movie render. Use a fresh player after changing the set. For example, with the frozen booth player above, run

```sh
for f in 0 147 850 1332 1404 1982; do
  LD_LIBRARY_PATH="$PWD/build/oidn-2.5.1.x86_64.linux/lib:${LD_LIBRARY_PATH:-}" \
    SCULPT_PIPELINE=1 SCULPT_HIP=1 SCULPT_RESIDENT=1 SCULPT_EMPTY=1 \
    "$work/play" "$work" gpu-still 12 "$f" "$((f+1))"
done
```

Compare the sightline through Corin’s window at 147, the shelf above Vale at 850 and both ends of the push. Check the sun on the leather in the wide view. Keep the window emitter above the view and clear of the sun path.

The [room](counter.nim) uses `sculpt/storefront` for two jobs. `shopfront` mounts a bay by its sill, facing local +Z. A zero projection omits the awning. `shelfPlan` checks ordered rows against a shelf width at compile time. Each row specifies the first item's centre relative to the shelf midpoint and a reserved width per item, including handle clearance. The check covers that one-dimensional reservation. Inspect the actual meshes for depth, height and rotation. Use `checkedShelf` for runtime input and iterate `shelfPlaces` to dress each mount.

## Show the Nim directions under the film

Use the verified 12-shot folder containing `You-Quit.srt`, `.work/film`, `.work/mix.wav` and `.work/verified.json`. The [source edit](tell/source_cut.py) pairs the uncompressed frames with excerpts from [you_quit_scene.nim](you_quit_scene.nim) on the same clock. It preserves all 1,983 frames and performs no 3D rendering. It needs Pygments, Inter, JetBrains Mono and TeX Gyre Termes in addition to the café tools.

```sh
mkdir -p /tmp/you-quit-source
python3 -B examples/cafe/tell/source_cut.py /tmp/you-quit-booth/hero /tmp/you-quit-source
```

The result is `You-Quit-Source.mp4`. The highlighted cues are editorial annotations. The source file groups poses, eyelines and cameras by function, so the 24 excerpts follow the action across sections. After changing the scene, check the line references in `CUES` with `--proof` before encoding. The line count omits blank and comment-only lines and covers this scene file, including alternate edits and delivery controls. The set, cast, renderer and audio preparation are separate.

For a separate acting comparison, `bash examples/cafe/tell/render.sh /tmp/you-quit-booth/hero /tmp/tell` renders two short GPU takes into a fresh folder. At 14.10 s, `const glance = atCorin` keeps Tovin on his partner and `const glance = door` sends his eyes toward the exit. Both return to Corin at 15.43 s. The optional comparison uses the Cartograph sound-design department for the keyboard clicks.

## Phone review

After verification, make a small local copy for reviewing dialogue, framing and cuts on a phone. This preserves the complete 2.40:1 frame and 24 fps. The target is about 17 MB for 82.625 seconds. Judge hair, skin and fabric on the master.

```sh
out=/tmp/you-quit-booth/hero
ffmpeg -n -v error -i "$out/You-Quit.mp4" -i "$out/.work/mix.wav" \
  -map 0:v:0 -map 1:a:0 -vf 'scale=1296:540:flags=lanczos,setsar=1' \
  -c:v libx264 -preset slow -b:v 1500k -maxrate 2250k -bufsize 3000k \
  -profile:v high -level 3.1 -pix_fmt yuv420p -g 48 -movflags +faststart \
  -colorspace bt709 -color_primaries bt709 -color_trc bt709 \
  -c:a aac -b:a 128k "$out/You-Quit-Mobile.mp4"
```

## Final render

Use `--final` for production and `--native` for development comparisons. Each compiles its own [render channel](../sculpt/AUTHORING.md#choose-a-render-channel). New snapshots record the channel in the checked input list and in `.work/film/final.json`. A legacy snapshot keeps its frozen player and prints a warning. Both paths currently use `addReaction` for the cast. Native sampling does not enable volumetric cheeks.

Point the command at an existing prepared café output. A paused preview works. The first command below is an optional proof of frames 329–331. The second renders or resumes the whole film, encodes it and checks the result.

```sh
bash examples/cafe/quit.sh /tmp/you-quit --final 329 332
bash examples/cafe/quit.sh /tmp/you-quit --final
```

The first invocation builds the current scene and freezes its player, dialogue and timing under `final/.work`. Subsequent invocations check those inputs and reuse them. Keep using the parent output path. Move the entire `final/` directory aside before starting a revised scene. Preview frames and the preview player stay separate.

The [engine preset](../sculpt/AUTHORING.md#deliver-a-final-render) delivers 2304 × 960 at 24 fps with level-two faces and temporal stabilization. It keeps the eye focus and aperture described below. Proof ranges write PPMs to `final/.work/film/` and skip encoding. Starting at a cut avoids replaying earlier frames for history. Allow about 13.2 GB for all 1,983 PPMs plus room for the build and movie. The full command writes `final/You-Quit.mp4`, captions, a still and the verification report.

### GPU render

**Start with the [default fused renderer](#hardware-ray-queries).** For OpenGL comparisons, rehearse with `--pipeline` and judge fine detail with `--hero`. Both are development modes. Use [`--final`](#final-render) for production. See the [measured timings and full-size crops](../sculpt/AUTHORING.md#check-detail-before-a-long-render) before budgeting a long render.

On a [compatible Linux Radeon](../sculpt/AUTHORING.md#keep-denoising-and-film-on-the-gpu), run both proofs from the same prepared café folder. These commands cover frames 121–126, including Tovin’s blink. The end frame is exclusive. Each mode freezes its own player and keeps its own history.

```sh
SCULPT_GPU="7900 XTX" SCULPT_SPP=4 bash examples/cafe/quit.sh /tmp/you-quit --pipeline 121 127
SCULPT_GPU="7900 XTX" SCULPT_SPP=4 bash examples/cafe/quit.sh /tmp/you-quit --hero 121 127
```

Compare `0121.ppm`, `0124.ppm` and `0126.ppm` under `pipeline/.work/film/` and `hero/.work/film/` at 100%. Hero traces at 4608 × 1920 and filters and stabilizes on the GPU before reducing to 2304 × 960. In `hero/.work/film/final.json`, check for `"sensor":"gpu-cinematic-2x"`, `"denoise":"OIDN-HIP"` and `"samplesPerOutputPixel":16` at the default settings.

The full hero export uses H.264 at CRF 10 with grain tuning to preserve fine detail. Expect larger MP4s. The PPMs remain the uncompressed source for judging texture and edges. Proof ranges skip encoding.

For more samples set `SCULPT_SPP` to an integer from 4 to 1024. This controls colour samples per **sensor** pixel in GPU modes. Use a fresh prepared output for a different count. Keep the same setting on resume. For example, `SCULPT_SPP=16` with `--pipeline` gives the same total colour sample budget as the default `--hero` at a different spatial resolution. Omit the range to finish the edit. Production `--final` remains separate.

To reproduce the native 16-sample row, use a second prepared folder with the same inputs and no prior `pipeline/` snapshot.

```sh
SCULPT_GPU="7900 XTX" SCULPT_SPP=16 bash examples/cafe/quit.sh /tmp/you-quit-16 --pipeline 121 127
```

Compare `pipeline/.work/film/` with `resident/.work/film/` using the same card, dialogue and cut. Inspect `final.json` for `gpuPipeline/transport-v5` and `OIDN-HIP`. The pipeline requires HIP and stops if shared images are unavailable. The production `--final` path is unchanged.

To repeat the timing comparison, start with a prepared folder that has no prior GPU snapshots. Keep the code and input files fixed for both runs.

```sh
for mode in resident pipeline; do
  for range in "0 8" "121 133"; do
    read -r first past <<< "$range"
    SCULPT_GPU="7900 XT" SCULPT_HIP=1 WORKERS=12 SHOT_JOBS=1 \
      bash examples/cafe/quit.sh /tmp/you-quit "--$mode" "$first" "$past"
  done
  grep ' ms$' /tmp/you-quit/"$mode"/.work/rolls/{0,121}/log
done
```

Compare the elapsed frame lines, including posing and file output. Report frames 0 and 121 separately for startup, then compare the median of each remaining range. The driver can cache compiled shaders between jobs. For a first-use comparison, record which shaders were already compiled. A resumed job may replay frames for history.

For GPU geometry updates, per-hit eye and hair shaders, resident skin and HIP denoising, use the development preset below. It writes its own frozen player and frames in `resident/`. Start on a cut to avoid replaying history. One shot runs at a time by default. Use `SCULPT_HIP=0` to select CPU denoising explicitly.

```sh
bash examples/cafe/quit.sh /tmp/you-quit --resident 0 3
bash examples/cafe/quit.sh /tmp/you-quit --resident 121 124
```

See [streaming geometry](../sculpt/AUTHORING.md#stream-animated-geometry) for the remaining CPU work and visual differences. The following commands use the older hybrid renderer with CPU centre rays.

Use a prepared dialogue folder as above. The first command checks one close-up. The second continues the whole edit and runs encoding and verification. Set `SCULPT_GPU` to a discrete renderer model. The default is `7900 XTX`. A missing model stops the job before tracing. The hybrid script builds with `-d:sculptDevelopment -d:animWithGl -d:sculptGlOnly`.

```sh
bash examples/cafe/quit.sh /tmp/you-quit --gpu-preview 329 330
bash examples/cafe/quit.sh /tmp/you-quit --gpu-preview
```

The [GPU delivery path](../../src/sculpt/finalrender.nim) uses four rays per 2304 × 960 pixel, level-two faces, a persistent EGL context per shot and cut-aware temporal filtering. Two shots run concurrently by default. Set `SHOT_JOBS=1` for a single context. See `gpu-preview/.work/rolls/<cut>/log` for device and tracing time and `gpu-preview/.work/film/final.json` for delivery settings. The player, sound and timing are frozen under `gpu-preview/.work`. Use a new output for changed inputs.

In the hybrid `--gpu-preview` mode, the GPU traces triangles and tapered strands. It shades tiles and paired materials per hit and traces sunlight and two-layer RGB skin scattering. Older callbacks supply full material samples at visible pixel centers and vertex colors for secondary hits. Fiber highlights, opacity at defocused edges and environment sampling can differ from production. The host still prepares the scene, refits or rebuilds the BVH, runs OIDN by default, stabilizes frames and encodes the movie. Start a new output directory for transport-v5. Compare the same frames for eyes, hair, glasses and lighting.

#### Single-GPU timing

New `--pipeline` and `--hero` snapshots automatically [prepare the next pose during tracing](../sculpt/AUTHORING.md#overlap-animation-and-single-gpu-tracing). Eyebrows use indexed surface projection on both CPU and GPU paths. A previously frozen player keeps its old code. To use the updates without touching an ongoing render, copy only the dialogue inputs into a new parent directory.

```sh
takeDir=$(mktemp -d /tmp/cafe-xt.XXXXXXXX)
mkdir "$takeDir/.work"
cp -r /tmp/you-quit/.work/{voices,timing.json,mix.wav} "$takeDir/.work/"
SCULPT_GPU="7900 XT" SCULPT_SPP=4 SHOT_JOBS=1 WORKERS=12 \
  bash examples/cafe/quit.sh "$takeDir" --pipeline 0 24
```

For a serial control use `SCULPT_OVERLAP=0` in a separate fresh take. This disables only scheduling. The eyebrow index stays enabled. Check the renderer in `pipeline/.work/film/final.json`. A restart with complete frames skips them, so use clean directories for timing.

The original camera edit ran on one RX 7900 XT with four colour samples per sensor pixel, level-two faces, shared HIP denoising and cut-aware history. Each row times one player process from launch through the last PPM, including setup. Compilation, audio and video encoding are excluded. The baseline predates both changes.

| Shot | Frames inclusive | Before | Both changes | Less elapsed time |
|---|---:|---:|---:|---:|
| Table | 0–23 | 71.81 s | 41.85 s | 41.7% |
| Tovin | 121–144 | 46.48 s | 35.06 s | 24.6% |
| Corin | 213–224 | 26.48 s | 17.34 s | 34.5% |
| Vale | 500–511 | 25.94 s | 20.26 s | 21.9% |
| **Native total** | **72 frames** | **170.70 s** | **114.51 s** | **32.9%** |
| Hero, Tovin | 121–126 | 36.29 s | 33.57 s | 7.5% |

All 78 before/after PPM pairs matched byte for byte. Hero traces four times as many sensor pixels, with about five seconds per frame spent tracing on this card. A repeat of the six Hero frames took 35.23 s. Treat the small Hero gain as variable under load. See the [timings](../../evidence/cafe-overlap.csv) and [100% crops](../../evidence/cafe-overlap.png).

A separate test kept the eyebrow index enabled and changed only `SCULPT_OVERLAP`. The same player rendered frames 0–11 and 121–132 in 58.87 s with overlap off and 48.25 s with it on. All 24 matched the original pixels. This comparison covers a shorter range, so its 18.0% saving cannot be added to the table percentages.

For planning, the 24 shots in the original edit contain 412 table frames, 809 Tovin, 363 Corin and 399 Vale. Charging the measured range once per shot and its median interior frame time for the remaining frames gives roughly **68 minutes before and 47 minutes after** on this XT at native resolution. This is an estimate for 1,983 frames. The sample covers only one camera setup per shot type and other work was running on the workstation.

#### GPU traversal and glasses

The current [GPU tracer](../../src/sculpt/gpu_trace.nim) checks each bounding box once. It follows the nearer child immediately and saves the farther child's entry distance and node data. When the ray returns, it can skip that child if it already hit something closer. The distance stays at full precision. This also applies to shadow and skin rays.

On Tovin frames 121–123, skipping the second test of the nearer box alone took 1,018 ms of GPU time per warm frame. Saving both distances took 673 ms. Keeping the node data too took 615 ms. Deferring normal calculations gave no further gain. These small experiments guided the choice of shader. The longer runs below measure the whole player.

GPU1 (RX 7900 XT) ran the same ranges and settings as above. The control already includes eyebrow indexing and overlap. The middle column changes only traversal. The last column adds Vale’s fitted glasses. All runs used fresh frame folders, a single player at a time, 12 workers and four samples per sensor pixel. Native uses 2304 × 960 and Hero uses 4608 × 1920 resolved to the same output.

| Shot | Control | New traversal | With glasses refit |
|---|---:|---:|---:|
| Table 0–23 | 41.73 s | 29.94 s | 31.26 s |
| Tovin 121–144 | 34.98 s | 19.90 s | 19.71 s |
| Corin 213–224 | 17.19 s | 10.82 s | 10.97 s |
| Vale 500–511 | 20.15 s | 12.17 s | 12.78 s |
| **Native total** | **114.04 s** | **72.83 s** | **74.71 s** |
| Hero, Tovin 121–126 | 33.45 s | 18.37 s | 18.59 s |

All 78 uncompressed frames matched the control byte for byte after the traversal change. Median GPU tracing time after the first frame fell by 49–52% across the five ranges. Total elapsed time fell by 36.1% at native and 45.1% for Hero. See [per-shot timings and exact matches](../../evidence/cafe-traversal.csv). With the refit, only the 24 table and 12 Vale frames changed. Using the same per-shot estimate as above gives **about 27 minutes** for the native edit with fitted glasses. This projects from the samples and excludes audio and encoding.

Fit once with `fitSpectacles(role)` and call `art.wearSpectacles(headMount, fit)` on each pose. The [players](../outskirts/players.nim) bind the frames to each actor’s neutral mesh. The pads sit on the nose, the rims clear the brow and cheeks, and the arms pass over the ears. A paired CPU/GPU material lets light through the lenses according to ray angle. The glasses follow the head rigidly. Check [front and profile views](../../evidence/vale-eyewear.png) and [café crops through a blink](../../evidence/cafe-glasses.png). Run `./sculpt test glasses` for contact and clearance checks. Use a new take to avoid mixing the costumes or their temporal history.

#### Ray workgroups

New `--pipeline` and `--hero` players use 4×8 ray workgroups, a separate loop for descending through internal BVH nodes and up to eight outstanding render bands during host preparation. Each band still has the same sample budget. Nim generates the GLSL workgroup layout and CPU dispatch counts from the same dimensions. The shader calculates the starting pixel row from its compiled workgroup height. No shot settings change.

On GPU1 (RX 7900 XT), the median trace times on frames 122–124 after starting at 121 were 551 ms for 2×8, **423 ms for 4×8**, 619 ms for 8×8 and 671 ms for 16×8. The separate descent loop brought 4×8 to 414 ms. These short probes selected the configuration. Changing the number of primitives per leaf affected pixels, so that change stayed out.

Both sides of this comparison use the fitted glasses and the original camera edit. The control reruns the previous player. The two new runs use the same rebuilt player. Each range has a fresh process, fresh output, a warmed shader cache and its own cut-aware history. Wall times include startup, pose preparation, tracing, HIP denoising, film and writing. The last column compares median GPU time excluding each range’s first frame.

| Shot | Control | New | Repeat | GPU trace, control → new |
|---|---:|---:|---:|---:|
| Table 0–23 | 30.70 s | 21.63 s | 23.91 s | 727 → 480 ms |
| Tovin 121–144 | 19.86 s | 14.73 s | 14.52 s | 608 → 409 ms |
| Corin 213–224 | 10.71 s | 8.86 s | 8.07 s | 551 → 342 ms |
| Vale 500–511 | 12.52 s | 10.38 s | 9.62 s | 685 → 459 ms |
| **Native total** | **73.78 s** | **55.60 s** | **56.13 s** | — |
| Hero 121–126 | 18.45 s | 14.51 s | 13.51 s | 2,442 → 1,623 ms |

All 78 PPMs from each new run matched the fitted reference byte for byte. The [timing log](../../evidence/cafe-workgroups.csv) includes the SHA-256 of each range’s PPM files concatenated in frame order. See the [100% crops](../../evidence/cafe-workgroups.png). Native wall time fell by 24–25%. The original 1,983-frame edit projects to **19.0–19.2 minutes** with the same per-shot calculation, excluding compilation, audio and encoding. This is an estimate on one card under varying workstation load.

On the wide shot, host work during tracing took 472–517 ms per warm frame, compared with 480–483 ms for the GPU. These intervals overlap. Check both when profiling ensemble scenes. On the close-ups, GPU tracing still takes longer.

#### Persistent geometry

Start a new `--pipeline` or `--hero` take to pick up these changes. An existing player snapshot keeps its original renderer. [The café set](counter.nim) now builds the room and dressing once with `staticSet`. The actors and steam still animate on the shot clock. Each actor binds the face layout once per level of detail. See [stream animated geometry](../sculpt/AUTHORING.md#stream-animated-geometry) for the authoring pattern and counters.

This comparison reruns the 4×8 player above on GPU1 (RX 7900 XT) with the same original camera edit and fitted glasses. Each range starts a fresh player with its own history, 12 host workers, four samples per sensor pixel, level 2 faces, OIDN-HIP and 2304 × 960 delivery. Hero traces at 4608 × 1920. Wall times include startup through the last PPM. The last column compares the full geometry stream with the median uploaded after the first frame, in decimal MB. It excludes film, material samples and other buffers.

| Shot | Previous | Persistent | Repeat | Geometry per warm frame |
|---|---:|---:|---:|---:|
| Table 0–23 | 20.90 s | 18.57 s | 18.76 s | 51.70 → 14.15 MB |
| Tovin 121–144 | 14.36 s | 13.87 s | 13.97 s | 20.59 → 5.04 MB |
| Corin 213–224 | 8.13 s | 7.53 s | 7.61 s | 24.39 → 3.92 MB |
| Vale 500–511 | 9.50 s | 9.14 s | 9.04 s | 24.72 → 5.22 MB |
| **Native total** | **52.88 s** | **49.11 s** | **49.38 s** | |
| Hero 121–126 | 13.38 s | 13.04 s | 13.05 s | 20.59 → 5.06 MB |

A third run after adding an early check for invalid face layouts took **49.28 s native** and **13.05 s Hero**. All three runs matched all 78 control frames byte for byte, including the [100% crops](../../evidence/cafe-workgroups.png). See [timings, geometry counters and frame hashes](../../evidence/cafe-persistence.csv). The older player predates the new geometry counters, so those cells are blank. On the table shot, 668,164 primitives avoided full reconstruction per warm frame. Of those, 615,144 needed only a camera-facing update. Median host work during tracing fell from 461 to 396–399 ms. GPU tracing stayed near 479–480 ms.

Native elapsed time fell 6.6–7.1% across these four short ranges. They include four cold starts. Applying the earlier per-shot calculation to the 1,983-frame edit gives about **17.6 minutes** versus 18.5 for this control, excluding compilation, audio and encoding. The full edit was not timed. The six Hero frames saved about 2.5%, with GPU tracing still taking about 1.6 seconds per warm frame.

### Faster render

Use the same prepared parent directory as above. The first command tests the second door check. The second renders or resumes the whole edit and makes the film.

```sh
bash examples/cafe/quit.sh /tmp/you-quit --native 329 332
bash examples/cafe/quit.sh /tmp/you-quit --native
```

The [native delivery mode](../sculpt/AUTHORING.md#faster-delivery-for-dialogue) keeps 2304 × 960 output, level-two faces, temporal stabilization and 24 fps. The camera spends four rays per pixel on discs around the actors’ heads and one elsewhere. The standard preset still uses the full supersampled sensor. The two modes keep independent snapshots under `native/` and `final/`.

[The scheduler](quit_shots.py) assigns whole shots from the frozen player's cut list to parallel processes. Each has its own history and frame directory. Finished frames are hard-linked into the film directory. Partial shots replay from their own cut. Set `WORKERS` for the total ray worker budget and `SHOT_JOBS` for concurrent cameras (defaults 22 and 3). Reduce the latter on machines with little free RAM. Check per-shot logs in `native/.work/rolls/<first-frame>/log`.

## Recordings with pauses

Run `./sculpt show word-timing` and `./sculpt test word-timing`. The [score](quit_score.py) derives the start of each take from the preceding PCM length, pause and overlap. The grouped timestamps are local to each recording in centiseconds. Each group gives one onset per word, then a single release. Split a group when the speaker pauses. Match the words to the script, check weak consonants against the audio and keep breaths out of the spoken intervals.

`fitWords` takes ordered `Phone` events and a sequence of `WordWindow` tuples. Both clocks use local 48 kHz samples. Each tuple maps a half-open rehearsal interval to the corresponding recorded interval. Silence between recorded words becomes a rest even if the scratch reading ran them together. Feed the result to `speechTrack` and use measured levels with `actorLine`. Only the shape timing comes from eSpeak. The voices heard in the film come from the stereo WAV. Phone placement within a word is an estimate.

For the long admission, `hearOut(8)` keeps the listeners from trying to interject. The two chuckles use the same pulses on cheeks, lips and shoulders. Use `pitch` on the compiled player to inspect frame, seat, downward pitch in degrees and mouth aperture. Check frames 1416–1443 for a closed mouth, followed by a new attack on frame 1445.

## Compare expressive speech

Use `./sculpt show diction` and `./sculpt test diction`. This experiment lives in the development channel. Preview and production use `speechTrack`. New `--native`, `--pipeline` and `--hero` builds use `expressiveSpeech` and individual teeth. Frozen players retain their original behavior. To see the difference on the same recordings, give the study the existing prepared work directory and a **new** output directory.

```sh
bash examples/cafe/diction.sh /tmp/you-quit/.work /tmp/mouth-study
```

Open `/tmp/mouth-study/Mouth-study.mp4`. The two sides share the actor, camera, light, clock and voice. The head is held still to isolate articulation. Listen for the open-to-rounded transition in Tovin's “how,” Corin's change from “you” to “quit,” and Vale's lip contacts in “backup plan.” The study joins three excerpts at 24 fps, cutting the 48 kHz mix at the same frame boundaries. To encode already rendered frames, append `--encode`.

In a development shot, pass the fitted phones straight into the new track. Compile with `-d:sculptDevelopment`.

```nim
import sculpt/development

let fitted = phones.fitWords(windows, duration)
let track = expressiveSpeech(fitted, duration, amount=0.75)
let line = actorLine(who, start, voice, track, levels)
```

The amount runs from 0 (original) to 1 (full, the default). Use `actorPlan` and `playAt` as usual. The additional motion is applied during delivery. A raw `articulate` call still returns the original timing guide. Full strength holds each M, B or P contact for at least 42 ms around its cue, covering the nearest 24 fps sample. The phonemes within each word still use estimated timing.

### Match effort to the voice

Pass one RMS level per 480 audio samples from the isolated speaker to `actorLine`. The jaw and lips anticipate louder vowels by 20 ms. A longer window centred 40 ms behind the voice adds tension around the eyes, brows and nostrils. The response uses the uncompressed level measurements before the voicing control saturates. It leaves smiles, the recorded timing and the director's emotional cues intact.

Use `expressiveSpeech(fitted, duration, effort=0)` to disable just this response. The default is 1. If the recording gain changes, scale `referenceRms` (default 0.115) by the same ratio. Keep it fixed across a take. Without recorded levels, the track uses its existing phonetic motion. In the booth cut, compare frames 991 and 1009 during “Nothing happened!” with the quieter ending at 1454. Check that the lips still close on P in “happened.”

## Compare teeth and tongue

Run `./sculpt show dental-identity` and `./sculpt test dental-identity`. A development build binds twelve anterior crowns and two scalloped gum bands once per cast member. Fitted mouth width, bite, maturity and the stable rest-face key determine the proportions, wear, alignment and enamel. Face subdivision and speech samples reuse this fit.

```sh
bash examples/cafe/diction.sh /tmp/you-quit/.work /tmp/dental-study --dental
# Inspect an individual Corin frame at higher magnification.
/tmp/dental-study/study /tmp/you-quit/.work /tmp/detail 4 683 684 1 --detail
```

In `Mouth-study.mp4` both sides speak at full strength. The left uses `withStockTeeth` for the shared crowns and jaw-driven tongue. The right uses the new rig. Use `--encode-dental` with existing pairs. Add `--stock` to the detail command for the same control.

For a development shot, pass the whole sample to `carrySpeech` after directing the face. This preserves facial accents and uses the same clock for the tongue and posture.

```nim
let p = plan.playAt(int(t))
let pose = change.directLook(actor.role, t, p.speech.face).carrySpeech(p)
art.addReaction(site, actor, pose.body, pose.mark, pose.crown)
```

For a locked head, pass `tongue=p.speech.tongue` to `addCastHead` or set `pose.body.tongue` before rendering. The four controls in `TonguePose` run from zero to one. They represent tip, blade, back and forward reach. The surface follows the mandible and deforms from phone targets. It does not solve contact against a palate or simulate back teeth. Rehearsal timing within recorded words remains approximate.

## Lenses and checks

In the original edit, the close-ups focus on the posed eye midpoint at f/11. The shared camera uses f/12. This take uses `cinematic` to capture 2304 × 960 and resolve in linear light. At one sample per capture pixel, `photograph(..., samplePupilOnce=true)` samples across the thin lens, giving four rays per output pixel. Depth and ID follow that sampled ray. Leave the option off for pinhole picking. The option has no effect at higher sample counts.

[Review](quit_finish.py) compares decoded pictures with every source frame and checks for consecutive duplicates. It measures the sound offset against the master separately for all twelve readings. Review `.work/review.jpg` and `.work/verified.json` after encoding.
