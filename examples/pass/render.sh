#!/usr/bin/env bash
# Use a new output directory for each run.
set -euo pipefail
if [[ $# == 8 && $1 == grade ]]; then
  mode=grade
  src=$(cd -- "$2" && pwd)
  frames=("$src"/frames/{0000..0143}.lin)
  for file in "${frames[@]}" "$src"/{flight.wav,events.json,audio.json,pass.mp4}; do
    [[ -s "$file" ]] || { echo "Missing $file. Render film with KEEP_LINEAR=1 first." >&2; exit 2; }
  done
  shift 2
elif [[ $# == 2 && ( $1 == film || $1 == weather ) ]]; then
  mode=$1
  shift
else
  echo "usage: bash examples/pass/render.sh film|weather new-directory" >&2
  echo "       bash examples/pass/render.sh grade film-directory new-directory film stops bloom halation grain" >&2
  exit 2
fi
mkdir -- "$1"
out=$(cd -- "$1" && pwd)
shift
cd -- "$(dirname -- "$0")/../.."
build=(nim c --path:src -d:release --nimcache:"$out/cache" --hints:off)
if [[ $mode == grade ]]; then
  "${build[@]}" -o:"$out/grade" examples/sculpt/grade.nim
  printf '%s\n' "$*" > "$out/settings.txt"
  "$out/grade" "$out/frames" "$@" "${frames[@]}" | tee "$out/grade.log"
  cp "$src"/{flight.wav,events.json,audio.json} "$out/"
  source_audio="$src/pass.mp4"
  codec=(-c:a copy)
else
  "${build[@]}" -o:"$out/pass" examples/pass/summit.nim
  if [[ $mode == weather ]]; then
    "$out/pass" "$out/clear" 1440 1152 6 0 43 143 --clear --linear
    "$out/pass" "$out/cloud" 1440 1152 6 0 43 143 --linear
    exec python3 -B examples/pass/verify.py "$out"
  fi
  flags=()
  if [[ ${KEEP_LINEAR:-0} == 1 ]]; then flags+=(--linear); fi
  "$out/pass" "$out/frames" 1440 1152 6 {0..143} "${flags[@]}" | tee "$out/render.log"
  cp "$out/frames/events.json" "$out/"
  python3 -B examples/pass/sound.py "$out"
  source_audio="$out/flight.wav"
  codec=(-c:a aac -b:a 256k)
fi
ffmpeg -n -v error -framerate 24 -i "$out/frames/%04d.ppm" -i "$source_audio" \
  -map 0:v:0 -map 1:a:0 -c:v libx264 -crf 13 -preset slow -pix_fmt yuv420p \
  -movflags +faststart "${codec[@]}" "$out/pass.mp4"
python3 -B examples/pass/verify.py "$out"
