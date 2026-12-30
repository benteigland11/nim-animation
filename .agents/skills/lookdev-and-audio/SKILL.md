---
name: lookdev-and-audio
description: Wayfinding guide for lighting, calibrated materials, radiometric metering, fast visual scouting, 48 kHz sound design, voice acting, and film scoring in nim_animation. Load when lighting a shot, tuning lookdev, running scout/diff checks, or building synchronized audio.
---

# LookDev, Audio & Verification Loop

Picture, physics, acting, and audio share one 48 kHz integer clock. Pair `./sculpt show <topic>` with the four repo-local department workshops under `departments/`.

## 1. Lighting, Materials & LookDev Metering

- **Department workshop:** `departments/lookdev/DEPARTMENT.md` and `departments/lookdev/metrics.py` (linear luminance percentiles, dynamic range in stops, clipped-white %, highlight hue skew, A/B delta-E).
- **Catalog topics (`./sculpt show`):** `linear-palette`, `industrial-metal`, `optical-print`, `realism`, `lived-in` (`src/sculpt/palette.nim`).
- **Flagships:** `examples/ford_gt/light.nim`, `examples/breakwater/bay.nim`, `examples/chipped/chipped.nim`.
- **Essentials:** Motivate a raking key (side-grazing angle, real shadow contrast), give glossy surfaces real sky/cloud gradients to reflect, use calibrated linear RGB from `src/sculpt/palette.nim` (never raw sRGB floats), tonemap with `fmAgX`, and vary lens tightness instead of wide-only diorama framing.

## 2. Sound Design, Voice & Music (`--domain sound`)

| Discipline | Department Guide | Topics & Flagship Examples |
|---|---|---|
| **SFX & hybrid foley** | `departments/sound-design/DEPARTMENT.md` (`departments/sound-design/validate.py`) | `./sculpt show foley`, `plate-sound`, `candle-sound` -> `examples/breakwater/sound_rig.nim`, `examples/alpine_helipad/heli_sound.nim`, `examples/sfx/foley_library_audition.nim` |
| **Directed voice acting** | `departments/voice/DEPARTMENT.md` (`cg/universal_voice_director_nim`) | `examples/voice_director/you_quit_cafe.nim` |
| **Orchestral & film score** | `departments/music/DEPARTMENT.md` | SFZ/SoundFont (`render.py`) and generative score (`film_score.py`) pipelines |

## 3. Fast Scout, Diff & Verify Loop (`--domain verify`)

```sh
./sculpt inspect scene.nim --frames 0,24              # Preflight + clearance (./sculpt show preflight, assembly-audit)
./sculpt scout scene.nim --frames 0,24,48 --meter     # 2-spp OIDN stills + LookDev metrics.py + sheet.png
./sculpt scout scene.nim --light-sweep --meter        # 4-azimuth sun sweep + radiometric report
./sculpt scout scene.nim --playblast --arcs           # Low-spp motion playblast MP4 + trajectory arcs
./sculpt turntable asset.nim --rigs overcast,rake,night --meter  # Multi-rig lookdev turntable + sheet.png
./sculpt comp build/aov/ --out build/graded.png --preset alpine --meter  # Re-grade AOV passes + LookDev meter
./sculpt dailies --wipe v1.mp4 v2.mp4 --out wipe.mp4  # Dailies slate/timecode burn-in or side/split wipe MP4
./sculpt deliver build/frames --out out.mp4 --audio mix.wav --check-motion  # Encode & verify BT.709 H.264 MP4
./sculpt sheet frames/ --out sheet.png                # Contact sheet with optional --audit JSON badges
./sculpt sheet --compare before.png after.png --out diff.png  # Side-by-side visual regression proof
./sculpt audio-check build/out/mix.wav                # 48 kHz WAV QA (peak, LUFS, DC, edge clicks, loops)
```

- **Worked review harnesses:** `examples/breakwater/review.sh` (end-to-end render/review script) and `examples/ford_gt/check_race.nim` (programmatic shot verification).
- Always visually inspect the rendered contact sheets (`sheet.png` / `diff.png`) at start, key beats, and end before committing to full sample counts.
