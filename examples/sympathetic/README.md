# Sympathetic

A 27-second film at 24 fps. A bow draws rising notes from a brass plate and pale sand gathers along the still lines. One drop of water ignores two notes, breaks into ripples on the third and is pulled in two on the fourth. The bow lifts, and in the silence the halves drift together.

[Score](score.nim) holds the notes, the film clock and the recording settings. [Sympathetic](sympathetic.nim) holds the set, bow, lights and eight shots. [Sound](sound.nim) renders the track from the same recordings.

| Seconds | Shot | Plate |
| --- | --- | --- |
| 0–3.6 | A bow enters the dark | quiet |
| 3.6–7.0 | First figure | 177 Hz |
| 7.0–10.5 | From above | 463 Hz |
| 10.5–13.1 | Sand clears a ring around the drop | 870 Hz |
| 13.1–16.6 | The drop erupts, up to 80 times slower | 870 Hz, bowed harder |
| 16.6–19.5 | The drop is pulled in two | 1048 Hz |
| 19.5–21.7 | The grid, and the bow lifts | 1048 Hz, then silence |
| 21.7–27 | The halves meet | silence |

## What is simulated and what is directed

The plate's resonances, the sand and the liquid are computed. The four notes are resonances of this plate. The drop is not shaken at the strength the sand feels, which would turn it to spray. `dropLift` and `dropPull` in the score set its shaking and sideways pull. The dish that brings the halves together is far deeper than a real plate's, and `drag` in the liquid stands in for losses the depth-averaged model leaves out.

## Rebuild

Run from the repository root. The first run records sand and water to `build/sympathetic/cache` in about two minutes. Later runs reuse it until a note, the clock or the plate changes.

```sh
nim c -d:danger -o:build/sympathetic/score examples/sympathetic/score.nim
build/sympathetic/score build/sympathetic/top          # flat top view of the whole film
nim c -d:danger -o:build/sympathetic/sound examples/sympathetic/sound.nim
build/sympathetic/sound build/sympathetic/sympathetic.wav
./sculpt audio-check build/sympathetic/sympathetic.wav
nim c --threads:on -d:release -d:sculptDevelopment -d:animWithGl --path:src --path:. \
  -o:build/sympathetic/sympathetic examples/sympathetic/sympathetic.nim
build/sympathetic/sympathetic --mode stills --frames 140,245,372,462,503,640
build/sympathetic/sympathetic --mode movie --width 960 --samples 12 --out build/sympathetic/frames
```

Output is twice the given width. `SCULPT_GPU` picks the graphics card. `--first` and `--past` split the film between cards; start each part on a cut (frames 87, 168, 252, 315, 399, 468 and 521).

## Notes for a retake

* Grid lines get thicker with more sand. Lower the grain count in the score for finer figures.
* Bright brass glows red with ordinary bloom, because each colour channel passes the bloom threshold separately. Keep bloom near 0.01 on polished warm metal.
* Leave the drop's underside open. A closed shell above the plate renders black.
