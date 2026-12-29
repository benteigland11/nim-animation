# A screenplay of scenes

Start with [One More Morning](crossing.nim). This development study joins four existing sequences in two acts. It leaves the feature screenplay in `story/` untouched. The [two-set test](../../tests/sculpt/feature.nim) shows how to write dialogue directly on the page, replace a reading and check where the next scene starts.

```nim
import sculpt/feature

# cab and bay are filmSet bindings. Both takes contain aligned RecordedLine values.
let story = screenplay("Going home", 24):
  company:
    Juno as guarded
    Max as stern

  act "On the road":
    scene outward, "Wait", cab, firstTake(0):
      interior "Cab", evening
      featuring Juno, Max
      establish wide
      Juno "Wait. Wait.", smile
      onWord "wait", 2:
        close Max
        Max.looksAt Juno

    scene bridge, "The river":
      exterior "Bridge", evening
      action "The last car crosses."
      finish 12

  act "Above the clouds":
    scene home, answer, finalTake()
```

## Author once, edit separately

- The first name after `scene` is a unique key. Titles and placement can change independently. A scene can contain its own [filmmaking directions](../cafe/YOU_QUIT.md#direct-the-scene), refer to an existing `FilmScene` like `answer`, or describe a visual passage with a fixed frame count. Visual passages need a matching composition or rendered source. Text in `action` describes that footage.
- `company` defines reusable styles. A set can have its own actor enum, eye marks, cameras and action vocabulary. Match actors by recording name, ignoring case. Use `featuring` to inherit the defaults or a local `roles` block for overrides. A local `natural` inherits the company style. Moods, gestures and gaze are scene-local. The renderer still supplies actor identities, assets and the set.
- Inline directions compile as a constant. Recordings bind once when the screenplay is assembled. Access the original typed tracks through `story.scenes.outward.tracks`. Use `story.scenes.outward.direction` for the reading with the inherited styles applied.
- `story.plan.positionAt(f)` locates a film frame. It reports the scene key, act, zero-based local frame, one-based shot, frame within the shot, and both clocks in 48 kHz samples. `story.plan.filmFrameAt("home", 0)` finds the opening of the last scene. A longer first reading shifts that opening without changing later local timing.
- `story.plan.reviewCut([onlyShot("outward", 2), whole("home")])` builds a separate edit. Use `excerpt("home", 5, 36)` for original local frames 5 through 35. Trims retain the source frame numbers. Each key appears once per edit. Edits use hard cuts at one integer frame rate. `editList()` exposes picture and sound ranges with exclusive ends.

## Rebuild the review

Run `./sculpt test feature` and `./sculpt show feature`. For a local copy, set `studies` to the folder with Ridge.mp4, Tovin-call.mp4 and Tovin-orbit.mp4. Set `booth` to the [director’s development snapshot](../cafe/YOU_QUIT.md#render-the-directors-reading) with its player, mix, timing, cuts and rendered shot 9. The supplied recording uses frames 1312 through 1508. Use the compiled cuts when replacing it.

```sh
dest=$(mktemp -d)
nim c -d:sculptDevelopment --nimcache:"$dest/cache" -o:"$dest/screen" examples/film/crossing.nim
"$dest/screen" "$booth/timing.json" > "$dest/edit.json"
"$booth/play" "$booth" reading > "$dest/booth.json"
python3 -B examples/film/crossing.py "$dest/edit.json" "$studies" "$booth" "$dest"
python3 -B examples/film/reading.py "$dest/edit.json" "$dest/booth.json" "$dest/One-More-Morning.mp4"
```

The full plan runs 2,247 frames at 24 fps. The 461-frame MP4 uses one of the café’s twelve shots, the original café dialogue window and three silent studies. The two older 16:9 portraits are center-cropped for the 1152 × 480 review. The standalone HTML embeds that MP4, the screenplay and the complete café source. Click a scene heading to play from its first frame.
