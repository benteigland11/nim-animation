# One More

Corin has three chances to get a good picture. She looks for the countdown,
gets caught by the first flash, tries too hard on the second and finally
laughs at the person just outside the booth. The lens stays put so you can
compare a posed smile with the expression she lands on by accident.

## Watch the timing

| Film frames at 24 fps | Performance |
| --- | --- |
| 0–53 | Lean towards the switch. The first flash at 30 interrupts the search. Eyes and breath react before the recoil settles. |
| 54–103 | Glance to a friend, reset the shoulders, face the lens and hold a polite smile. |
| 104–135 | Anticipate the second flash at 112. Squeeze both eyes shut and peek through one lid. |
| 136–239 | Hold one corner of the mouth down. Let two bouts of laughter fold and lift the torso through the last exposure at 198. |
| 240–299 | The rollers deliver three monochrome portraits from the shutter ticks. |

## Direct a laugh

Start with `./sculpt show laughter` and [the performance](booth_act.nim).
Give each expulsion an onset and length in seconds and a strength in (0, 1].
The score checks the timing at compile time when declared as a constant.
Lengths range from 0.08 to 0.8 seconds. Air pulses must be ordered and
separate. Jaw anticipation and shoulder recovery can overlap.

```nim
import sculpt/[laughter,tailoring]
const phrase = chuckle([(1.00'f32, 0.22'f32, 0.84'f32),
                        (1.28'f32, 0.17'f32, 0.54'f32)])
let sample = phrase.laughAt(Tick(52000))
let face = expression(smile=0.68).laughing(sample)
let body = Stance().laughing(sample)
```

Direct the underlying smile, gaze and large movements separately.
`laughing` layers small movements over them. Use `sample.air` on the sound
clock. The actor's mouth leads the sound and the shoulders follow it.
[The performance](booth_act.nim) also feeds the same stance to the collar
and the dressed body, and [the renderer](one_more.nim) bakes cheek motion
once for the whole take.

## Render

From the repository root, with the Sculpt renderer, FFmpeg, Cartograph sound
design department and Python environment for sound and lookdev installed
(including OpenCV), choose a new directory.

```sh
bash examples/outskirts/one_more.sh /tmp/one-more
```

The script produces `One-More.mp4` and `One-More-Strip.png`. Allow about 8 GB
for the linear buffers and intermediate pictures in `.build`. Use the same
command with `--cut` to rebuild the mix, print and video from existing frames.
Rerender after changing any performance or lighting cues.

The portrait uses three shutter times and two samples per time at native
1920 × 1080. The three print negatives use nine samples at the central
instant with the viewing flash disabled. [The print insert](booth_print.py)
composites them into a moving strip with a shaded slot and paper shadow.
[The sound stage](booth_sound.nim) tracks breath, fabric and mouth at 300 Hz.
[The mix](booth_mix.py) combines the engine's dry vocal model with a
trimmed, pitched nonverbal chuckle generated with OpenAI Sound
(`booth_chuckle.wav`), plus mechanism sounds made with the department's
CC0 foley library and synthesis. The film has no music or dialogue.

[The check](booth_review.py) compares every decoded frame to its source,
checks flash peaks against shutter events, and compares the five decoded
sound arrivals to the stereo master. Inspect `.build/review.jpg` and play
the film with sound to judge the actual timing.
