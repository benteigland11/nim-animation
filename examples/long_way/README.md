# The Long Way

[The Last Second](transmission/README.md) uses the same cast and dialogue renderer on seven planetary landscapes.

A 22⅓-second short with Corin Dace and Edrin Vale. One exchange runs through seven locations. Corin looks to camera right, Vale to camera left. Each new piece of the route appears as they remember it. The last cut takes us behind them.

## Script and scenery

| At | Picture | Dialogue |
| --- | --- | --- |
| 0.00 | **Viaduct.** A train crosses under the city. Corin glances at Vale. Stay on her while he answers. | **Corin** You said you knew a shortcut. **Vale** I did. |
| 3.04 | **Market.** Match her position against the fruit stalls. A cloth lifts off the rail behind her. | **Corin** Through the market? |
| 4.79 | **Temple.** Vale looks back toward the swinging bell. | **Vale** Past the old bell. |
| 6.21 | **High pass.** Corin takes in the peaks. Her brow goes up. | **Corin** Over a mountain? |
| 8.08 | **Reverse on the pass.** The bird continues across the cut. Vale drops his eyes. | **Vale** You were telling me a story. |
| 10.58 | **Harbor.** Corin begins her line before the cut. The beacon sweeps across the water as she turns back. | **Corin** I finished that story at the lighthouse. **Vale** I know. |
| 14.29 | **Study.** Sunlight through the window. Hold on Vale as he hears her question and considers his answer. | **Corin** Then why did we keep walking? **Vale** You were still holding my hand. |
| 19.17 | **Overlook.** Pick them up from behind on the last word. A train passes. They keep walking. | Wheel strikes and air. |

## Performance

[The score](lines.tsv) has one line per turn. The ten edited mono WAVs use the project's established Pocket TTS 1.0.3 stock casting, Alba for Corin and Marius for Vale. Each part was recorded as a continuous paragraph, separated into turns and adjusted for pitch and timing. The WAVs are the inputs for a repeatable render. Replacing spoken text requires replacing its reading too.

[Preparation](prepare.py) maps eSpeak NG phone cues into each recording's active interval and measures levels at 100 Hz. This is approximate lip sync. [The shot](journey.nim) analyzes the recordings with `readDelivery`, makes an `actorPlan` per performer and samples the same 48 kHz clock through all cuts. The listener keeps breathing and reacting while off screen. Gaze, cheek and brow accents, shoulder turns and the direction of the light are specific to this exchange.

Use `./sculpt show backplate` for screen-space coverage. Give the CPU studio a `cameraPlate(width,height,move(pixels))` of nonnegative linear RGB in row order. A camera ray sees the plate through the remaining transmittance after foreground intersections, including stray hairs and glasses. It does not illuminate the actor or define depth. Light for the location separately. Set framing, focus blur and tracking on the source. This take approximates scene radiance from already graded footage. The reverse angle uses consecutive frames of the same mountain view. The final shot uses the original two-character footage.

## Rebuild

The source directory must contain these original project movies. Only the market, bell and mountain plates supply location audio. [The mix](mix.py) adds wind, surf and train wheels around the exchange.

| File | Project |
| --- | --- |
| Ridge.mp4 and Window.mp4 | [Outskirts, Act I](../outskirts/README.md) |
| First-light.mp4 | [First light](../market/FIRSTLIGHT.md) |
| evening-wind.mp4 | [Evening wind](../bell/README.md) |
| print.mp4 | [Over the pass](../pass/README.md) |
| The-Answer.mp4 | The boat and lighthouse sequence |
| Overlook.mp4 | [Walking beside Corin](../outskirts/BESIDE.md) |

Use the Sculpt CPU toolchain, the Cartograph sound department, the [performance](../performance/BUDGET.md) Python dependencies, eSpeak NG, OpenCV, Pillow, fontconfig and FFmpeg. Choose a fresh directory for the first run.

```sh
bash examples/long_way/render.sh /tmp/long-way /path/to/plates
bash examples/long_way/render.sh /tmp/long-way /path/to/plates --cut
```

The second command remixes and encodes existing pictures. Rebuild from scratch for timing, camera or performance changes. The film runs at 24 fps, 1152 × 480 with a 48 kHz stereo track. The exports include a clean MP4, optional SRT and illustrated script. [Review](review.py) compares each decoded picture to its source and checks audio timing across every spoken line. Inspect the contact sheet in `.work/review.jpg` and listen through the cuts.
