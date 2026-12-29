# You Quit (Morning Café — formerly *Except Thursdays*)

Tovin tries to ease into telling Corin and Vale that he quit his job twenty minutes ago — Corin reads him in two seconds flat. The [twelve lines](lines.tsv) take 82½ seconds, including breathing silences, Corin's silent reaction cut during Tovin's confession, and the warm closing beat across the walnut table.

## Playing the scene

[Thursday](thursday.nim) plays every seat at the same sample of the conversation, including the two listeners in a close-up. Three wide shots open the nervous stall, hold the 1.65s breathing silence after *"without disappearing"*, and return to all three smiling across the table. The [café](counter.nim) is built in metres, with a round walnut table, stoneware, three streams of steam, window light, opal pendants and a leather booth. The cameras stay on the open side of the table. In singles only the featured actor is submitted for drawing, so offscreen actors cast no shadows. The mugs stay on their saucers.

### Add a person or prop

Run `./sculpt show ensemble` and `./sculpt test ensemble`. Import `sculpt/subtext`.

1. Give the actors a seat enum and the possible targets a mark enum. The second enum includes props. Aim each seat toward the group so targets stay forward in that seat's coordinates.
2. Declare one `const` array of `sightTrack` values. The compiler checks the time between shifts. Let the eyes leave first and the head catch up.
3. Sample every actor plan. Call `sightAt` on the rehearsal marks and `directLook` to pose each body. Finish posture and facial direction before solving eye contact.
4. Resolve the posed world targets once with `ensembleTargets(sites,roles,poses,looks,marks,targets,t)`. In this scene `marks` maps seats to actor targets and `targets` holds the rehearsal positions, including coffee. Use the result for each seat in `addReaction`. This second pass lets two actors meet each other's eyes while a third watches either of them. It also handles a cycle of three looks, regardless of drawing order.
5. On a fast turn, run the resolved point through `site.limitGaze(role,pose,target)` first. It bounds the direction in the rotated head frame until the head catches up. The defaults are 21° horizontally and 14° vertically, chosen for these close-ups. It leaves targets inside the cone unchanged. Inspect the eyes frame by frame at 15.5 and 22.2 seconds. Run `.work/play /path/to/output/.work audit` from the output directory to list the affected frames and seats.

### Chin movement and focus

A table is close enough that following it with the head can turn a small glance into a bow. Use `directLook(..., pitchShare=0.21)` to take 21% of the usual vertical head motion while preserving the horizontal turn, the intended eye target and explicit pitch offsets. The final `limitGaze` keeps the actual gaze within the eye rig's range. Here the cups are a direction cue, so the pupils can stop short of a literal lock on a mug.

Use `carrySpeech(..., nodShare=0.54)` for the lift and tilt of a spoken accent. It leaves the shoulders, side turns and jaw alone. Both shares default to 1. To measure the combined result, run `.work/play .work pitch` in the output directory. Each row gives the frame, visible seat and final forward axis pitch in degrees, positive downward.

Inspect frames 272, 366, 495 and 663. Corin glances down, Tovin gathers his thoughts, then he keeps watching Vale through “Wait a minute.” Vale finishes by looking across at Corin. The former cut reached about 32° downward. This take stays under 7°.

For sharp outlines, close-ups track the axial distance to the posed eye midpoint at f/11. The shared shot uses f/12 with a fixed world mark between the rows. The `cinematic` preset denoises 2304 × 960 at two samples per capture pixel before a linear reduction to 1152 × 480. Compare hair, frames of glasses and seams at their final size. The source is already filtered when it reaches FFmpeg.

### Sound and timing

The source recordings are the edited mono WAVs under `voices/`. They use Pocket TTS stock voices Alba for Corin, Marius for Vale and Jean for Tovin, with pitch and pacing edits. Replace the corresponding WAV when changing a line. [Score](score.py) shares the [Long Way](../long_way/README.md) rehearsal and alignment tools. The phone timing is estimated from eSpeak NG and fitted to the recorded interval. Mouth movement also follows measured voice levels. Direction cues and cuts are in [Thursday](thursday.nim).

[Room](room.py) keeps the three voices at fixed seats even when the camera moves. Filtered fragments of the readings form the distant murmur. A steam wand and ceramic impacts come from the counter. There is no score.

## Rebuild

Use the Sculpt CPU toolchain with Embree and Open Image Denoise, the Cartograph sound department, eSpeak NG, FFmpeg, fontconfig, NumPy, SciPy, OpenCV, soundfile and Pillow. Start with a new destination. The edited takes are included, so the build does not download models or require a GPU.

```sh
bash examples/cafe/render.sh /tmp/thursdays
bash examples/cafe/render.sh /tmp/thursdays --cut
```

The second command remixes and encodes existing frames. After an interruption during rendering, run `bash examples/cafe/render.sh /tmp/thursdays --resume` with unchanged inputs. It uses the original executable, skips completed frames and replaces truncated ones. Rebuild from scratch for timing, lens or performance changes. [Review](finish.py) checks the decoded pictures against their sources, compares the soundtrack with each spoken interval and prints the script using frames from the cut. Check the contact sheet in `.work/review.jpg` and listen to the MP4 at speed. Output is 1152 × 480, 24 fps and 48 kHz stereo with optional SRT captions.
