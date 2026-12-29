# Evening wind

A gust turns a clapper, lifts a silk sail and rings a bronze bell. Three angles share six seconds of motion. The camera follows the embroidered cloth in one take. In the edit, it cuts under the bell just before the second strike and returns to the terrace as the cloth settles.

## Rebuild

Run from the repository root on Linux with Bash, Nim 2.2.10, Embree 4, Open Image Denoise 2, FFmpeg with libx264, ffprobe and Python 3 with NumPy, SciPy, Pillow, SoundFile, pyloudnorm and pedalboard. The soundtrack uses the workstation's Cartograph Sound Design department in `.cartograph/departments/sound-design`, including its `foley_lib`. A bare checkout needs that department installed to mix sound. The two visual comparisons run without the sound library.

Use fresh paths. Keep both takes and their frame folders until the edit is complete.

```sh
bash examples/bell/render.sh wide /tmp/bell-wide
bash examples/bell/render.sh detail /tmp/bell-detail
bash examples/bell/render.sh cut /tmp/bell-cut /tmp/bell-wide /tmp/bell-detail
```

Open `evening-wind.mp4` in each folder. The wide and cut are 704 × 396. The detail shot is 960 × 540. Each has 144 frames at 24 fps and a stereo master of 288,000 samples per channel. The cut uses the wide listener throughout, frames 38–63 from a new camera under the bell, and frames 64–111 from the detail take. The second camera's source frames are downsampled for the edit.

`verify.py` decodes both streams, checks duration, changes between frames, clipping and five individual arrival times against the WAV. Before the edit it checks both cameras for identical impact times, impulses, cloth speeds and wind. The five strikes are a regression expectation for this gust. Update that check if you change the load. Inspect `review.png` and watch the edit with sound to judge the cuts and motion.

## Reuse the techniques

- **Contacts.** In [bell.nim](bell.nim), `rigging` integrates a damped pendulum between two stops at 48 kHz. The limit comes from the bead and rim radii. The event pass checks the actual gap at each retained hit. The moving bar drives a 14 × 38 XPBD cloth grid with a 600 Hz solver. Wind load on the bar is approximate. The cloth has no self-contact or force feedback into the pendulum.
- **Sound.** Run `./sculpt show foley`. Call `soundStage(duration)` once for an edit. Feed `impact` the tick, impulse in N·s, listener and source point. Use `control` for increasing sample times on continuous tracks. Export `cueSheet()` outside the render callback, since shutter samples and repeated frame seeks would duplicate events. The Python [Stage](../../src/sculpt/foley.py) delays direct hits and reflections by distance at 343 m/s. Continuous textures use emission time. [sound.py](sound.py) layers recorded transients with modal resonance and drives the cloth texture from tip velocity at 120 Hz. There is no music.
- **Lighting.** Run `./sculpt show backlight`. A finish such as `enamel(dye,0,0.8).backlit(0.51)` routes part of the direct solar response through the sheet while retaining opaque coverage. The shader lowers transmission on the gold pattern. This is a thin-sheet approximation for direct sunlight in RGB and spectral rendering. The distant mountains are a procedural environment, with actual meshes for the temple, trees and leaves.
- **Motion.** Run `./sculpt show shutter`. Pass `adaptShutter` a take, frame and a callback returning the camera and matching world-space landmarks. Sample the same camera angle throughout an exposure. The planner measures each projected path through the shutter midpoint and increases time slices for fast motion. Keep landmarks in front of the near plane. Additional slices cost scene builds and rounded-up ray counts. The bell uses 15 cloth marks, a 162° shutter and up to 12 slices in the detail take. The impact close-up uses a 90° shutter.

## Check a change

```sh
bash tests/sculpt/check.sh --foley
./sculpt test backlight
./sculpt test shutter
bash examples/bell/render.sh compare /tmp/bell-light
bash examples/bell/render.sh motion /tmp/bell-motion
```

The first comparison toggles transmission on the sail at frames 0, 82 and 143, saves linear radiance and checks finite pixels. The second holds the shutter angle fixed on frame 82. It compares two 24-sample schedules against a 96-sample render of the same moving cloth. The error is RMS over decoded 8-bit RGB values in the rendered PPMs. This tests one source of temporal aliasing. It cannot establish realism on its own.

## Review notes

On the shared CPU workstation, frame 82 measured 3.17 levels of RMS error at 3 × 8 samples and 0.97 at 12 × 2. The corresponding frame times were 1.78 and 2.73 seconds. The 24 × 4 reference took 7.52 seconds. The reduced stepping is easiest to see along the moving fringe. The wide and detail render logs summed to 258 and 485 seconds respectively, excluding setup, sound and encoding. Machine load varied during the run.

Both masters passed the sound audit. All five encoded impacts peaked at zero lag against the corresponding WAV window in each take. The wide master measured −19.50 LUFS and the moving close-up measured −19.42 LUFS.

Against the [OpenAI reference](https://openai.com/index/animating-worlds/), the backlit cloth is the strongest comparison. The landscape still reads as layers, the foreground leaves are visibly faceted and the fabric lacks the weight of a thick scarf. This study exercises a clapper hitting a rigid stop. It does not test the reference's harder interaction between cloth and a moving animal.
