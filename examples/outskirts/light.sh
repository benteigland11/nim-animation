#!/usr/bin/env bash
# Retain the display-ready PPM frames for editing and comparison.
set -euo pipefail
if [[ $# != 2 || ! $1 =~ ^(morning|coda|all|test)$ ]]; then
  echo 'usage: bash examples/outskirts/light.sh morning|coda|all|test NEW_DIRECTORY' >&2
  exit 2
fi
width=${WIDTH:-1152}
if [[ ! $width =~ ^[1-9][0-9]*$ ]] || ((width % 24)); then
  echo 'Use a positive width divisible by 24.' >&2
  exit 2
fi
mkdir -- "$2"
out=$(cd -- "$2" && pwd)
cd -- "$(dirname -- "$0")/../.."
compile() {
  nim c -d:release --path:src --hints:off --nimcache:"$out/cache" -o:"$out/light" "$@"
}
if [[ $1 == test ]]; then
  compile -d:checkOidn tests/sculpt/lighting.nim
  "$out/light"
  exit
fi
compile examples/outskirts/light.nim
render_take() {
  local mode=$1 name=$2 count=$3 samples=$4
  "$out/light" "$mode" "$out/$mode" 0 "$count" "$width" "${SPP:-$samples}" "${WORKERS:-22}" "${BOUNCES:-2}"
  ffmpeg -v error -framerate 24 -i "$out/$mode/%04d.ppm" -frames:v "$count" \
    -c:v libx264 -preset slow -threads 12 -crf 13 -pix_fmt yuv420p -movflags +faststart "$out/$name.mp4"
  ffprobe -v error -show_entries stream=width,height,avg_frame_rate,duration,nb_frames "$out/$name.mp4"
}
if [[ $1 != coda ]]; then render_take morning First-light 168 20; fi
if [[ $1 != morning ]]; then render_take coda Last-light 120 36; fi
if [[ $1 == all ]]; then
  cd -- "$out"
  printf "file 'First-light.mp4'\nfile 'Last-light.mp4'\n" > shots.txt
  ffmpeg -v error -f concat -i shots.txt -map 0:v -c copy -movflags +faststart Vale-light.mp4
fi
