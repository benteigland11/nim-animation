#!/usr/bin/env bash
set -euo pipefail
inputs=${1:?folder with breakwater.json gt.json and rescue.wav}
work=${2:?new work directory}
for input in breakwater.json gt.json rescue.wav; do test -s "$inputs/$input"; done
mkdir "$work"
df -h "$work"
export LD_LIBRARY_PATH="$PWD/build/oidn-2.5.1.x86_64.linux/lib:${LD_LIBRARY_PATH:-}"
flags=(-d:release --threads:on --hints:off --warnings:off -d:sculptDevelopment)
if [[ ${STREET_PACE:-0} == 1 ]]; then flags+=(-d:streetPace); fi
if [[ -n ${MISS_FRAMES:-} ]]; then flags+=("-d:missFrames=$MISS_FRAMES"); fi
nim c "${flags[@]}" -d:animWithGl -d:sculptRayQuery --nimcache:"$work/cache" -o:"$work/play" examples/crossing/film.nim
player=("$work/play" "$inputs/breakwater.json" "$inputs/gt.json" "$work")
nim c "${flags[@]}" --nimcache:"$work/soundCache" -o:"$work/profile" examples/crossing/profile.nim
"$work/profile" "$inputs/breakwater.json" "$work/edit.json" > "$work/profile.csv"
frames=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["frames"])' "$work/edit.json")
MPLCONFIGDIR="$work/.mpl" python3 examples/crossing/speeds.py "$work/profile.csv" "$work/Crossing-Speeds.png"
"${player[@]}" inspect | tee "$work/check.log"
nim c "${flags[@]}" -d:gtRace --nimcache:"$work/gtAudio" -o:"$work/foley" examples/ford_gt/apex_sound.nim
"$work/foley" "$work"
python3 examples/ford_gt/apex_mix.py "$work"
nim c "${flags[@]}" --nimcache:"$work/soundCache" -o:"$work/motors" examples/crossing/motors.nim
"$work/motors" "$inputs/breakwater.json" "$work"
python3 examples/crossing/mix.py "$work" "$inputs/rescue.wav"
./sculpt audio-check "$work/mix.wav"
"${player[@]}" film 0 "$frames" > "$work/movie.log"
bash examples/crossing/deliver.sh "$work" "$work"
for ((i=0; i<frames; ++i)); do
  printf -v frame '%04d.ppm' "$i"
  unlink "$work/film/$frame"
done
