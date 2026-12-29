# Building a Budget

A continuous 15 seconds from *The Unasked*, using lines 215 and 218 of [the V3 screenplay](../../story/17_the_unasked_v3_final.fountain). Vale and Corin are at the circulation counter. The news bulletin is off screen. Corin looks up from the drawer as Vale speaks. He turns toward her during a pause. Corin takes a breath during the end of Vale’s line. After she says “Edrin,” he starts to reply, then stops. The camera returns to her for “budget.” The file drawer breaks loose. They look back up.

## Render

From the checkout or extracted source root, use Nim 2.2, a C compiler, Embree 4, Open Image Denoise 2, Bash, Python 3 with NumPy, SciPy, soundfile, pyloudnorm and pedalboard, and FFmpeg with libx264, AAC and ffprobe. The source kit includes the sound department's DSP module. Choose a fresh output directory.

```sh
python3 -B examples/performance/readings/prepare.py
bash examples/performance/budget.sh library
nim c -r -d:release --path:src -o:library/delivery tests/sculpt/delivery.nim
nim c -r -d:release --path:src -o:library/actors tests/sculpt/actorplan.nim
nim c -r -d:release --path:src -o:library/prosody tests/sculpt/prosody.nim
nim c -r -d:release --path:src -o:library/posture tests/sculpt/speechmotion.nim
nim c -r -d:release -d:performed --path:src -o:library/sightlines tests/sculpt/sightlines.nim
nim c -r -d:release --path:src -o:library/speech tests/performance/speech.nim
```

The default compiles the [rehearsal stems](readings/README.md) with the actor plans. Use a different output directory for each take.

| VOICE | Performance |
| --- | --- |
| performed | The actors plan the exchange with no notes |
| note | Corin shakes her head on her first accent |
| listen | Vale hears Corin out through the pause |
| both | Both of those notes together |
| prosody | Earlier version with automatic head gestures and scripted reactions |
| directed | Original word-directed gesture study |
| scratch | Six shots and the eSpeak rehearsal |

```sh
VOICE=both bash examples/performance/budget.sh revised
```

The movie is `library/review/budget.mp4`. The assembly step checks picture length and decoded sound. It also writes a stereo WAV, a subtitle sidecar and a cue sheet. The default is 624 × 260, 14 samples, four processes and five workers each. Set WIDTH, SPP, LANES and WORKERS to change the budget. Width must be a multiple of 24. For individual frames, run `library/stage library/check 624 14 5 42 89 180 241 274 358`.

## Direct another performance

The default scene declares two lines, cast identities, starting positions, story props and camera cuts. [The actor plan](../../src/sculpt/actorplan.nim) decides when to look toward the other actor, prepare to speak, breathe, blink, raise a brow, shift weight or attempt a reply. The speaker's strongest acoustic accent sets the emphasis. The listener responds with a short delay. Both actors share the same clock. Each carries a repeatable breathing rate, reaction delay and gesture strength derived from the actor's identity.

[budget.nim](budget.nim) uses `actorLine` to place each reading on the 48 kHz scene clock. Pass the speaker enum, start sample, analyzed prosody, phoneme track and optional level curve. Build a plan per performer once. Sample `playAt` at each shutter time. Pass the face and breath to the rig, the posture to the head and the matching stance to the clothing. The sound mix samples the same intake and emphasis controls every 10 ms. A frame spans 2,000 samples.

The default `rehearseCast()` takes no notes. A director can change just the performance that needs attention.

```nim
let revised = rehearseCast([
  (archivist, directAccent(2, 1, Inflection.deny)),
  (professor, hearOut(2))
])
```

Line and accent indices start at one. The first note replaces the gesture on the first acoustic accent in the second line. Use `skipAccent(2, 1)` instead to omit that movement. The listener note lets Corin finish without Vale taking air, parting his lips or leaning in to speak. These choices do not shift the edit or change the spoken words. Conflicting notes, unknown accents and assignments to the wrong performer fail at plan construction. Recheck accent numbers after replacing a reading.

The scene still supplies the aligned mouth shapes, the drawer action, attention to that prop and the camera edit. The actor plan expects time-ordered lines without simultaneous voiced speech. A prior speaker can start an unvoiced reply during an internal pause of at least 350 ms. These choices are deterministic acting rules. They cannot determine the meaning of the dialogue. The old gesture and scratch modes retain the authored tracks in [direction.nim](direction.nim).

### Direct a phrase explicitly

Use `import sculpt/speech` for the shared controls. Define a phrase once and sample it in local ticks. A negative time lets the actor prepare before the first sound.

```nim
import sculpt/speech
const
  phones = speechTrack([(0, "m"), (3200, "a"), (11200, "u:"), (17200, "_")], 19200)
  thought = phrase(phones, 3200, understated, lead = 14400)
let movement = thought.deliver(4500)
let hesitation = heldReply(4500, 0, 12000)
```

The optional `levels` argument takes a normalized voice level every 480 samples. Without it, a jaw-based estimate drives the effort. Pass the returned face directly to the rig. It already shares the opening between jaw and lips. Use `voice` for throat and cheek effort, `dip` for head motion, `breath` for the torso and `inhale` and `emphasis` for the sound mix. The direction template resolves a named focus word and preparation length at compile time. The listener's held reply uses two marks in scene time. Its intake produces breath without voiced dialogue.

### Infer gestures from sound

Use an isolated mono 48 kHz PCM16 WAV per actor. For an audition, compile the small command below once. Pass new files to the resulting executable without recompiling or supplying a transcript.

```sh
nim c -d:release -o:library/listen examples/performance/listen.nim
library/listen examples/performance/readings/vale.wav examples/performance/readings/corin.wav
```

The output lists the line-local tick, pose family, strength, relative level and pitch change of each accent. Divide ticks by 48,000 for seconds. The longest internal pause has start and end ticks, both zero when no gap qualifies. The movie stores the same measurements under each line in `take1.json`.

```nim
import sculpt/prosody
let line = readDelivery(readFile("voice.wav"))
let speaker = line.motion.postureAt(24000)
let listener = line.answerPause().postureAt(24000)
```

Analyse once before the render loop. Pass the resulting posture through the existing rig as described below. For normalized 48 kHz mono samples, call `inferSpeech(samples, mirror = true, spacingMs = 460, strength = 0.8)`. This also works with samples from a procedural instrument. The movie embeds the WAV bytes at build time and checks the sample count against each performance track. Rebuild after swapping files.

The analyzer measures energy and periodicity in 48 ms windows every 10 ms. It folds large pitch outliers toward the speaker's median and compares short voiced regions on both sides of a peak. Relative loudness, local contrast and pitch change rank the candidates. Stronger peaks suppress nearby candidates so the head can settle. The speaker can lift, tilt, lean forward or draw back. The optional listener takes a breath-sized opening to move during the longest internal pause. This is an offline performance heuristic. Use clean stems because background noise, multiple voices and octave errors can change the result.

The inference takes no words. A rising contour can lift the head, but sound alone cannot reliably identify a denial or sarcasm. Select the directed version to specify a semantic gesture like the original shake on “not.” The prosody and directed controls preserve the earlier authored edit, attention, blinks, facial controls and speech mix. The default actor plan replaces those hand-timed facial and breathing cues.

### Direct gestures by hand

Use `sculpt/speechmotion` for head position, rotation and weight transfer. A beat lands on a thought. Leave space for the actor to hold the pose and for the shoulders to catch up. In [budget.nim](budget.nim), `onWord` resolves the chosen occurrence at compile time. The actors share the same six gestures. This branch is available with `-d:performed -d:directedGestures`.

```nim
import sculpt/speechmotion
const answer = speechMotion([
  inflect(9600, Inflection.deny),
  inflect(38400, Inflection.qualify, 0.8),
  inflect(81600, Inflection.insist)], mirror = true)
let posture = answer.postureAt(38400)
```

Times are line-local 48 kHz ticks. Sample from before the first word through the settling movement. The score checks the order, strength and minimum 200 ms spacing of the beats. Use `offer` for an opening, `qualify` for a tilted pause, `deny` for a single shake, `insist` to press forward, `withdraw` to pull away and `interject` to begin a reply. Mirroring reverses the lateral motion while preserving the forward lean. The shoulder curve averages earlier samples with a 96 ms lag. Each gesture settles without a playback history.

Call `pose.carrySpeech(posture)` inside the track passed to `followThrough`. Supply the same `posture.stance` to `dressTorso` and use the resulting head transform for spectacles and gaze targets. Resolve the partner's eye mark after both actors move. A second application of the stance shift would double the travel.

Add `-d:stillBody` to either build to disable just its speech gestures. In the earlier prosody comparison, during frames 81–125 the maximum separation of Vale’s eye midpoints in world space was 46 mm with inferred gestures and 57 mm with hand direction. For Corin during frames 157–193 it was 32 mm and 48 mm respectively. The camera path is the same. Focus follows the moving actor.

### Place the eyes

For a new cast or location use `import sculpt/subtext`. Give each performer an eye-height shoulder mount facing local +Z. Name the possible targets with an enum and use a constant track.

```nim
import sculpt/subtext
type Mark = enum news, colleague, drawer
const attention = sightTrack(news, [(2.8'f32, colleague), (9.9'f32, drawer)])
```

At each time sample, supply an array of world positions indexed by Mark. Call `sightAt` with the actor's mount and pass the result to `directLook`. Use the initial partner position to pose the body. Once all bodies are posed, replace the partner position with `eyeMark` from their actual pose. Resolve the track again and use `stageTarget` to get the final world point for `addReaction`. This avoids circular updates. It works for one performer looking among props, or several performers exchanging looks. Keep active marks in front of each actor and give each shift enough time to finish. The rig can add small involuntary eye movements around the requested mark.

## Coverage and limits

| Frames | Coverage |
| --- | --- |
| 0–54 | Both at the counter |
| 55–125 | Vale turns from the bulletin |
| 126–193 | Corin takes a breath and corrects him |
| 194–217 | Vale opens his mouth and checks himself |
| 218–263 | Corin finishes the correction |
| 264–331 | Screwdriver, release and drawer closing |
| 332–359 | Both return to eye contact |

To isolate mouth motion, build a second stage with `nim c -d:release -d:performed -d:literalMouth -o:library/control examples/performance/budget.nim`. Render frames 146 through 189 with both binaries at the same settings and use the same sound starting at sample 292000. Only the six mouth controls switch to the previous interpolation during speech.

The delivery test measures the sum of absolute second differences of normalized jaw opening sampled at 200 Hz. The values went from 1.433 to 0.653 for Vale and 1.175 to 0.527 for Corin. All eight bilabial onsets have zero jaw opening in the control signal. These are motion checks. They do not establish intelligibility, perceived realism or visible lip contact at every 24 fps shutter sample.

The drawer has separate close-up hand rigs with measured contact and its own camera coordinates. It shares timing with the room. This does not establish a continuous shoulder-to-hand solve. The short edit omits Corin blowing dust out of the runners. The scene has room tone, reflections and contact sounds, with no score.

For a version with permanent captions, breaths, room tone and drawer effects without voiced dialogue, run `python3 -B examples/performance/captioned.py library` after the main render. It requires FFmpeg with libass and the DejaVu Sans font. The output is `library/review/captioned.mp4`.
