#!/usr/bin/env bash
# Run from the repo root. Build, score, render and deliver a whole fight.
# render.sh INPUTS WORK [EXAMPLE]   EXAMPLE is rematch or underdog.
# INPUTS holds breakwater.json and gt.json, the two machines changing shape. They are made
# there if they are missing. QUIET=1 gives Underdog's first cut, without the traffic.
set -euo pipefail
inputs=${1:?folder for breakwater.json and gt.json}
work=${2:?new work directory}
fight=${3:-rematch}
for tool in bake ragdoll drive; do
  test -x "build/rigid/$tool" || { echo "This film needs nim-physics. Build it first: physics/README.md" >&2; exit 1; }
done
mkdir -p "$inputs" "$(dirname "$work")"
mkdir "$work"
export LD_LIBRARY_PATH="$PWD/build/oidn-2.5.1.x86_64.linux/lib:${LD_LIBRARY_PATH:-}"
flags=(-d:release --threads:on --hints:off --warnings:off -d:sculptDevelopment)
if [[ ! -s $inputs/breakwater.json || ! -s $inputs/gt.json ]]; then
  nim c "${flags[@]}" --nimcache:"$work/inputCache" -o:"$work/inputs" examples/rematch/inputs.nim
  "$work/inputs" "$inputs"
fi
if [[ $fight == underdog && -z ${QUIET:-} ]]; then flags+=(-d:busy); fi
nim c "${flags[@]}" -d:animWithGl -d:sculptRayQuery --nimcache:"$work/cache" -o:"$work/play" "examples/$fight/film.nim"
nim c "${flags[@]}" --nimcache:"$work/cueCache" -o:"$work/cues" "examples/$fight/cues.nim"
nim c "${flags[@]}" --nimcache:"$work/voiceCache" -o:"$work/voices" examples/rematch/voices.nim
# Settle the simulation once. The sound and every render process read these takes.
"$work/play" "$inputs/breakwater.json" "$inputs/gt.json" "$work" read
"$work/cues" "$inputs/breakwater.json" "$inputs/gt.json" "$work" "$work/cues.json"
options=()
if [[ $fight == underdog ]]; then options+=(--action examples/underdog/foley); fi
"$work/voices" "$work/cues.json" "$work/stems" "${options[@]}"
python3 "examples/$fight/mix.py" "$work/cues.json" "$work/stems" "$work/mix.wav"
for stem in "$work"/stems/*.f32; do unlink "$stem"; done
./sculpt audio-check "$work/mix.wav"
frames=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["frames"])' "$work/cues.json")
for k in 0 1 2; do "$work/play" "$inputs/breakwater.json" "$inputs/gt.json" "$work" preflight "$k" 3 & jobs[k]=$!; done
for k in "${jobs[@]}"; do wait "$k"; done
python3 examples/rematch/frames.py "$work/play" "$inputs/breakwater.json" "$inputs/gt.json" "$work"
bash examples/rematch/deliver.sh "$work" "${fight^}"
for ((i=0; i<frames; ++i)); do
  printf -v frame '%04d.ppm' "$i"
  unlink "$work/film/$frame"
done
